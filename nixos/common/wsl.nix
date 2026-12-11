{
  inputs,
  lib,
  ...
}:
{
  imports = [
    inputs.nixos-wsl.nixosModules.default
  ];

  wsl.enable = true;
  wsl.defaultUser = "hero";

  # WSL terminals can outlive the login session that owns the runtime directory.
  users.users.hero.linger = true;

  # Disable OpenSSH server in WSL
  services.openssh.enable = lib.mkForce false;
}
