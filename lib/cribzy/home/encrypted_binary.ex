defmodule Cribzy.Home.EncryptedBinary do
  use Cloak.Ecto.Binary, vault: Cribzy.Vault
end
