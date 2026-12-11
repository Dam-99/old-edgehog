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

defmodule Edgehog.Containers.Container.Deployment.Changes.DeploySecrets do
  @moduledoc """
  Deploys or reuses `Secret.Deployment` records for secrets referenced by the
  container and relates them to the container deployment.
  """

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(%{valid?: true} = changeset, _opts, %{tenant: tenant}) do
    with {:ok, container} <- Ash.Changeset.fetch_argument(changeset, :container),
         {:ok, device} <- Ash.Changeset.fetch_argument(changeset, :device),
         {:ok, container} <- Ash.load(container, [secret_refs: [:secret]], tenant: tenant) do
      inputs =
        (container.secret_refs || [])
        |> Enum.uniq_by(& &1.secret_id)
        |> Enum.map(fn secret_ref ->
          %{
            secret_id: secret_ref.secret_id,
            device_id: device.id,
            secret: secret_ref.secret,
            device: device
          }
        end)

      Ash.Changeset.manage_relationship(changeset, :secret_deployments, inputs,
        on_no_match: {:create, :deploy},
        on_match: :ignore,
        on_lookup: :relate,
        use_identities: [:secret_instance]
      )
    else
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
      _ -> changeset
    end
  end

  def change(invalid_changeset, _opts, _context), do: invalid_changeset
end
