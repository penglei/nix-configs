{
  # Key inventory only. Each destination account explicitly grants access.
  ssh.publicKeys = {
    yubikey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIQG7W1vDUCVEklJQtUtr9Jtp5hnY2k/cMGzOwNcfexY openpgp:0xFE192448(penglei)";
    short-term = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILaMyrbEgB4ciJge+7KGbnLvK0AnQxQhlZXgHUwztu4D short-term";
  };
  gpg = { sign_key = "9A1384327AFF7852"; };
}
