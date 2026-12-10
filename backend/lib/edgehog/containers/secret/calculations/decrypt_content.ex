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

defmodule Edgehog.Containers.Secret.Calculations.DecryptContent do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl Ash.Resource.Calculation
  def load(_query, _opts, _context), do: [:dek, :encrypted_content]

  @impl Ash.Resource.Calculation
  def calculate([], _opts, _context), do: {:ok, []}

  def calculate(secrets, _opts, context) do
    tenant = resolve_tenant(context.tenant)

    result =
      Enum.reduce_while(secrets, {:ok, []}, fn secret, {:ok, acc} ->
        case decrypt_content(secret, tenant.slug) do
          {:ok, plaintext} -> {:cont, {:ok, [plaintext | acc]}}
          :error -> {:halt, {:error, "failed to decrypt secret #{secret.id}"}}
        end
      end)

    case result do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decrypt_content(secret, tenant_slug) do
    with {:ok, unwrapped_dek} <- Edgehog.Secrets.unwrap_tenant_dek(tenant_slug, secret.dek) do
      Edgehog.Secrets.decrypt_with_dek(secret.encrypted_content, unwrapped_dek)
    end
  end

  defp resolve_tenant(%Edgehog.Tenants.Tenant{} = tenant), do: tenant

  defp resolve_tenant(tenant_id) when is_binary(tenant_id) or is_integer(tenant_id) do
    Ash.get!(Edgehog.Tenants.Tenant, tenant_id)
  end
end
