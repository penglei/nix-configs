"""Bounded LLDB formatters for Rust.

rustc's lldb_lookup.py trusts the memory it formats, but much of what a
debugger shows holds no value: the spare capacity an exhausted vec::IntoIter
points at, the end of a slice iterator, the unused slots of a B-tree node.
Its generic struct summary formats every field of every local in view,
through pointers too, so stale heap words get read as lengths:

- a str, String, OsString or Path passes its length to ReadMemory, which
  allocates it (GBs to TBs);
- a str whose read fails has no summary, and the struct summary falls back
  to one child per byte of its length (up to 2^32);
- a HashMap reads bucket_mask + 1 control bytes, a value object each;
- a BTreeMap has no provider: its nodes' spare MaybeUninit slots are
  formatted as initialized.

CodeLLDB then grows until the host hangs. The formatters here keep the
invariant a summary needs: its cost is bounded whatever the memory holds. A
string reads at most MAX_TEXT bytes, a hash table or B-tree is checked
against its own invariants before it is walked, and a MaybeUninit is never
descended into. Only summaries are bounded: expanding a garbage Vec by hand
still lists the children its length claims.

They go into the default category, which takes precedence over the "Rust"
one, so the load order does not matter:

    command script import $HOME/.config/lldb/rust_guard.py
"""

import functools

import lldb

STR_RE = r"^((&(mut )?)|(\*(const|mut) ))str$"
BOX_STR_RE = r"^(alloc::([a-z_]+::)+)Box<str,.*>$"
PATH_RE = r"^&(mut )?(std::([a-z_]+::)+)Path$"
STRING_RE = r"^(alloc::([a-z_]+::)+)String$"
OS_STRING_RE = r"^(std::ffi::([a-z_]+::)+)OsString$"
PATH_BUF_RE = r"^(std::([a-z_]+::)+)PathBuf$"
BTREE_MAP_RE = r"^alloc::collections::btree::map::BTreeMap<.+>$"
BTREE_SET_RE = r"^alloc::collections::btree::set::BTreeSet<.+>$"
HASH_MAP_RE = r"^(std::collections::([a-z_]+::)+)HashMap<.+>$"
HASH_SET_RE = r"^(std::collections::([a-z_]+::)+)HashSet<.+>$"
UNINIT_RE = r"^core::mem::maybe_uninit::MaybeUninit<.+>$"
NODE_REF = "alloc::collections::btree::node::NodeRef<"
NON_NULL = "core::ptr::non_null::NonNull<"

# Bytes of a string read at most; a longer one shows its prefix.
MAX_TEXT = 4096
# std's node::B: a node holds at most 2*B-1 keys and 2*B edges.
CAPACITY = 11
# A height beyond this cannot be a real tree: guards garbage roots.
MAX_HEIGHT = 48
# Buckets of a hash table walked at most: its control bytes are read at once.
MAX_BUCKETS = 1 << 24
# Entries collected at most; the rest are left out, not walked.
MAX_ENTRIES = 100_000
# Longest key summary used as a child name.
MAX_NAME = 120

# Escapes as in Rust's Debug for str: a summary is one line, and LLDB cuts it
# at its first NUL, which garbage is full of.
ESCAPES = {c: "\\u{%x}" % c for c in [*range(0x20), 0x7F]}
ESCAPES.update({0: "\\0", 9: "\\t", 10: "\\n", 13: "\\r", ord('"'): '\\"', ord("\\"): "\\\\"})

WRAPPERS = (
    "core::mem::maybe_uninit::MaybeUninit<",
    "core::mem::manually_drop::ManuallyDrop<",
    "core::mem::maybe_dangling::MaybeDangling<",
)


def safe_summary(f):
    """A summary of the raw value that never fails.

    A failed summary is worse than a wrong one: the struct summary then lists
    the value's children instead, as many as a garbage length claims.
    """

    @functools.wraps(f)
    def summary(valobj, _dict):
        try:
            return f(valobj.GetNonSyntheticValue())
        except Exception as e:
            return "<error: %s>" % e

    return summary


def field(ty, name):
    """`ty`'s field `name` as (offset, type), or None."""
    for i in range(ty.GetNumberOfFields()):
        f = ty.GetFieldAtIndex(i)
        if f.GetName() == name:
            return f.GetOffsetInBytes(), f.GetType()
    return None


def find(ty, name, prefix):
    """The type of a field `name` of a type named `prefix...`, at any depth.

    Without a Rust plugin LLDB sees an Option as nested Clang structs
    ($variants$ / Some$Variant / value / __0): this digs out its payload.
    """
    todo = [ty]
    while todo:
        ty = todo.pop()
        for i in range(ty.GetNumberOfFields()):
            f = ty.GetFieldAtIndex(i)
            fty = f.GetType()
            if f.GetName() == name and (fty.GetName() or "").startswith(prefix):
                return fty
            todo.append(fty)
    return None


def unwrap(ty):
    """The `T` of MaybeUninit<T> through its ManuallyDrop/MaybeDangling layers.

    MaybeUninit is a union of `uninit: ()` and `value`; the others hold their
    `T` as their only field (`value` or `__0`). Each layer starts at offset 0.
    """
    while (ty.GetName() or "").startswith(WRAPPERS):
        inner = field(ty, "value") or field(ty, "__0")
        if inner is None:
            break
        ty = inner[1]
    return ty


def first_pointer(v):
    """The address in the first pointer down `v`'s first fields, or 0: a
    RawVec's through RawVecInner, Unique and NonNull, a NonNull's own."""
    for _ in range(8):
        v = v.GetNonSyntheticValue()
        if v.GetType().IsPointerType():
            return v.GetValueAsUnsigned()
        v = v.GetChildAtIndex(0)
    return 0


def text(process, addr, length):
    """`length` bytes at `addr` as a string, reading at most MAX_TEXT."""
    if length == 0:
        return '""'
    n = min(length, MAX_TEXT)
    err = lldb.SBError()
    data = process.ReadMemory(addr, n, err) if addr else None
    if err.Fail() or data is None:
        return "<unreadable, len=%d>" % length
    s = '"%s"' % data.decode("utf-8", "replace").translate(ESCAPES)
    return s if n == length else "%s... (len=%d)" % (s, length)


@safe_summary
def slice_text(v):
    """&str, Box<str>, &Path: a pointer and a length."""
    return text(
        v.GetProcess(),
        v.GetChildMemberWithName("data_ptr").GetValueAsUnsigned(),
        v.GetChildMemberWithName("length").GetValueAsUnsigned(),
    )


@safe_summary
def vec_text(v):
    """String, OsString, PathBuf: the Vec<u8> down their first fields."""
    for _ in range(6):
        if (v.GetTypeName() or "").startswith("alloc::vec::Vec<"):
            return text(
                v.GetProcess(),
                first_pointer(v.GetChildMemberWithName("buf")),
                v.GetChildMemberWithName("len").GetValueAsUnsigned(),
            )
        v = v.GetChildAtIndex(0).GetNonSyntheticValue()
    return "<error: no Vec<u8> inside>"


class Entries:
    """A collection's entries as (key address, value address), in its order,
    with their types `key_ty` and `val_ty`. A value of size zero is none (a
    set's): its address is None.

    `error` is set instead when the collection does not hold together.
    """

    def __init__(self, v):
        self.entries = []
        self.error = None
        self.key_ty = self.val_ty = None
        try:
            self.walk(v)
        except Exception as e:  # a formatter must never take the debugger down
            self.corrupt("%s: %s" % (type(self).__name__, e))

    def corrupt(self, what):
        self.entries, self.error = [], "corrupt " + what


class Tree(Entries):
    """A BTreeMap's entries, in order."""

    def walk(self, m):
        length = m.GetChildMemberWithName("length").GetValueAsUnsigned()
        if length == 0:
            return
        root = m.GetChildMemberWithName("root")
        process = m.GetProcess()

        # Option<NodeRef>: `node` is a NonNull, so the Some payload is the
        # NodeRef itself at offset 0 (niche); find NodeRef's type from Some.
        node_ref_ty = find(root.GetType(), "__0", NODE_REF)
        if node_ref_ty is None or node_ref_ty.GetByteSize() != root.GetType().GetByteSize():
            return self.corrupt("root layout")
        h_off, _ = field(node_ref_ty, "height")
        n_off, n_ty = field(node_ref_ty, "node")
        leaf_ty = field(n_ty, "pointer")[1].GetPointeeType()

        root_addr = root.GetLoadAddress()
        err = lldb.SBError()
        height = process.ReadUnsignedFromMemory(root_addr + h_off, 8, err)
        node = process.ReadPointerFromMemory(root_addr + n_off, err)
        if err.Fail() or height > MAX_HEIGHT or node == 0:
            return self.corrupt("root")

        len_off, len_ty = field(leaf_ty, "len")
        keys_off, keys_ty = field(leaf_ty, "keys")
        vals_off, vals_ty = field(leaf_ty, "vals")
        self.key_ty = unwrap(keys_ty.GetArrayElementType())
        self.val_ty = unwrap(vals_ty.GetArrayElementType())
        key_size = keys_ty.GetArrayElementType().GetByteSize()
        # Zero for BTreeSet's SetValZST.
        val_size = vals_ty.GetArrayElementType().GetByteSize()

        def add(node, k):
            val = node + vals_off + k * val_size if val_size else None
            self.entries.append((node + keys_off + k * key_size, val))

        edges_off = None
        if height > 0:
            # Looking InternalNode up by name fails (LLDB renames `i32` to
            # `int` and so on); a leaf's `parent` points to one, though.
            parent = find(field(leaf_ty, "parent")[1], "__0", NON_NULL)
            internal = field(parent, "pointer")[1].GetPointeeType() if parent else None
            e = field(internal, "edges") if internal else None
            if e is None:
                return self.corrupt("tree: no InternalNode type")
            edges_off = e[0]
        ptr = process.GetAddressByteSize()

        # In-order walk with an explicit stack of (node, height, i, is_root).
        # An internal node at slot i first emits key i-1 (i > 0), then
        # descends edge i (i <= len): edge 0, key 0, edge 1, ..., edge len.
        stack = [(node, height, 0, True)]
        while stack:
            node, h, i, is_root = stack.pop()
            n = process.ReadUnsignedFromMemory(node + len_off, len_ty.GetByteSize(), err)
            # Only the root may be empty (a map emptied by removals keeps it).
            if err.Fail() or n > CAPACITY or (n == 0 and not is_root):
                return self.corrupt("node at 0x%x" % node)
            if h == 0:
                for k in range(n):
                    add(node, k)
            else:
                if 0 < i <= n:
                    add(node, i - 1)
                if i <= n:
                    child = process.ReadPointerFromMemory(node + edges_off + i * ptr, err)
                    if err.Fail() or child == 0:
                        return self.corrupt("edge at 0x%x" % node)
                    stack.append((node, h, i + 1, is_root))
                    stack.append((child, h - 1, 0, False))
            # Bounds the walk even when garbage edges form a cycle.
            if len(self.entries) > length:
                return self.corrupt("more entries than length %d" % length)
            if len(self.entries) >= MAX_ENTRIES:
                return
        if len(self.entries) != length:
            self.corrupt("walked %d entries, length says %d" % (len(self.entries), length))


class Table(Entries):
    """A hashbrown RawTable's entries, in bucket order."""

    def walk(self, raw):
        inner = raw.GetChildMemberWithName("table")
        mask = inner.GetChildMemberWithName("bucket_mask").GetValueAsUnsigned()
        items = inner.GetChildMemberWithName("items").GetValueAsUnsigned()
        buckets = mask + 1
        # hashbrown's bucket_mask_to_capacity: a table of 8 buckets or more
        # is at most 7/8 full, a smaller one leaves a bucket empty.
        capacity = mask if mask < 8 else buckets // 8 * 7
        if buckets & mask or items > capacity:
            return self.corrupt("table: %d items in %d buckets" % (items, buckets))
        if items == 0:
            return
        if buckets > MAX_BUCKETS:
            return self.corrupt("table: %d buckets, more than walked" % buckets)

        elem_ty = raw.GetType().GetTemplateArgumentType(0)
        if elem_ty.IsTypedefType():
            elem_ty = elem_ty.GetTypedefedType()
        # A map's element is (K, V); a set's is (T, ()).
        key, val = field(elem_ty, "__0"), field(elem_ty, "__1")
        if key is None or val is None:
            return self.corrupt("element %s" % elem_ty.GetName())
        self.key_ty, self.val_ty = key[1], val[1]
        size = elem_ty.GetByteSize()
        has_val = val[1].GetByteSize() > 0

        ctrl = first_pointer(inner.GetChildMemberWithName("ctrl"))
        err = lldb.SBError()
        data = raw.GetProcess().ReadMemory(ctrl, buckets, err) if ctrl else None
        if err.Fail() or data is None:
            return self.corrupt("ctrl at 0x%x" % ctrl)
        # A full bucket's control byte has its top bit clear; the element of
        # bucket i lies i+1 elements below ctrl.
        full = [i for i, b in enumerate(data) if b < 0x80]
        if len(full) != items:
            return self.corrupt("%d full buckets, items says %d" % (len(full), items))
        for i in full[:MAX_ENTRIES]:
            at = ctrl - (i + 1) * size
            self.entries.append((at + key[0], at + val[0] if has_val else None))


def btree_map(v):
    """A BTreeMap itself, or the one a BTreeSet wraps."""
    m = v.GetChildMemberWithName("map")
    return m.GetNonSyntheticValue() if m.IsValid() else v


def raw_table(v):
    """The hashbrown RawTable of a HashMap, or of the map a HashSet wraps."""
    v = v.GetChildMemberWithName("base").GetNonSyntheticValue()
    m = v.GetChildMemberWithName("map")
    if m.IsValid():
        v = m.GetNonSyntheticValue()
    return v.GetChildMemberWithName("table").GetNonSyntheticValue()


# A size is read off the collection itself, never from its children, so that
# a summary never walks it (the parent's struct summary asks for it eagerly).


@safe_summary
def btree_size(v):
    return "size=%d" % btree_map(v).GetChildMemberWithName("length").GetValueAsUnsigned()


@safe_summary
def hash_size(v):
    items = raw_table(v).GetChildMemberWithName("table").GetChildMemberWithName("items")
    return "size=%d" % items.GetValueAsUnsigned()


def child_name(value, i):
    s = value.GetSummary() or value.GetValue()
    if not s or len(s) > MAX_NAME:
        return "[%d]" % i
    return s


class MapSynth:
    """Children: each value, named by its key's summary; a set's: each
    element, as `[i]`."""

    def __init__(self, valobj, _dict):
        self.valobj = valobj
        self.found = None

    def update(self):
        self.found = self.walk(self.valobj.GetNonSyntheticValue())
        return False

    def num_children(self):
        return len(self.found.entries)

    def get_child_index(self, name):
        for i in range(self.num_children()):
            if self.get_child_at_index(i).GetName() == name:
                return i
        return -1

    def get_child_at_index(self, i):
        if not 0 <= i < len(self.found.entries):
            return None
        k_addr, v_addr = self.found.entries[i]
        key = self.valobj.CreateValueFromAddress("[%d]" % i, k_addr, self.found.key_ty)
        if v_addr is None:
            return key
        return self.valobj.CreateValueFromAddress(child_name(key, i), v_addr, self.found.val_ty)

    def has_children(self):
        return True


class BTreeSynth(MapSynth):
    def walk(self, v):
        return Tree(btree_map(v))


class HashSynth(MapSynth):
    def walk(self, v):
        return Table(raw_table(v))


def __lldb_init_module(debugger, _dict):
    summaries = (
        (slice_text, STR_RE),
        (slice_text, BOX_STR_RE),
        (slice_text, PATH_RE),
        (vec_text, STRING_RE),
        (vec_text, OS_STRING_RE),
        (vec_text, PATH_BUF_RE),
        (btree_size, BTREE_MAP_RE),
        (btree_size, BTREE_SET_RE),
        (hash_size, HASH_MAP_RE),
        (hash_size, HASH_SET_RE),
    )
    synthetics = (
        (BTreeSynth, BTREE_MAP_RE),
        (BTreeSynth, BTREE_SET_RE),
        (HashSynth, HASH_MAP_RE),
        (HashSynth, HASH_SET_RE),
    )
    for f, regex in summaries:
        debugger.HandleCommand('type summary add -e -F %s.%s -x "%s"' % (__name__, f.__name__, regex))
    for c, regex in synthetics:
        debugger.HandleCommand('type synthetic add -l %s.%s -x "%s"' % (__name__, c.__name__, regex))
    # Elsewhere (tokio's slots, Vec spare capacity seen raw) a MaybeUninit may
    # hold garbage too: never descend into one.
    debugger.HandleCommand('type summary add -s "<maybe uninit>" -x "%s"' % UNINIT_RE)
