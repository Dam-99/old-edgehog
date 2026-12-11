#
# This file is part of Edgehog.
#
# Copyright 2026 SECO Mind Srl
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# SPDX-License-Identifier: Apache-2.0
#

defmodule Edgehog.Tenants.Tenant.Changes.CreateTenantKEK do
  @moduledoc """
  Creates a Tenant KEK (Key Encryption Key) in OpenBao/Vault prior to persisting the tenant.
  """
  use Ash.Resource.Change

  alias Edgehog.Secrets

  require Logger

  @impl Ash.Resource.Change
  def change(changeset, _opts, _ctx) do
    Ash.Changeset.before_action(changeset, &create_tenant_kek/1)
  end

  defp create_tenant_kek(changeset) do
    slug = Ash.Changeset.get_attribute(changeset, :slug)

    case Secrets.create_tenant_kek(slug) do
      :ok ->
        changeset

      error ->
        Logger.error("Failed to create tenant KEK for #{slug}: #{inspect(error)}")
        Ash.Changeset.add_error(changeset, field: :slug, message: "failed to create tenant KEK")
    end
  end
end
