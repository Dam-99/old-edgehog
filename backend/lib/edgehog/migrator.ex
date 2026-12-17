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

defmodule Edgehog.Migrator do
  @moduledoc """
  Handles data and resource migrations for Edgehog tenants.

  This module executes migrations across existing tenants during application startup
  or release tasks, ensuring tenant-specific infrastructure (such as Key Encryption Keys
  in OpenBao/Vault) is provisioned and up to date.
  """

  alias Edgehog.Secrets
  alias Edgehog.Tenants.Tenant

  require Logger

  @doc """
  Runs migrations for all existing tenants.

  Iterates through all tenants in the database and ensures each tenant has a
  provisioned Key Encryption Key (KEK) in OpenBao/Vault.
  """
  @spec run_tenants_migrations() :: :ok
  def run_tenants_migrations do
    _ = Logger.info("Starting to migrate Tenants.")

    tenant_slugs =
      Tenant
      |> Ash.read!()
      |> Enum.map(& &1.slug)

    for tenant_slug <- tenant_slugs do
      Logger.info("Starting to migrate tenant #{tenant_slug}")

      :ok = ensure_tenant_kek(tenant_slug)
    end

    :ok
  end

  defp ensure_tenant_kek(tenant_slug) do
    case Secrets.create_tenant_kek(tenant_slug) do
      :ok ->
        :ok

      _error ->
        Logger.error("Migrator failed to create tenant KEK for tenant #{tenant_slug}")
        {:error, :tenant_kek_creation_failed}
    end
  end
end
