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

defmodule Edgehog.Containers.Container.Deployment.Changes.RelateNetworkOptions do
  @moduledoc """
  Attaches the target `:device_id` to each entry in the `:network_options`
  argument and relates them to the container deployment via
  `manage_relationship/4`.

  It also validates that every network option targets a network attached to
  the container.
  """

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(changeset, _opts, %{tenant: tenant}) do
    with true <- changeset.valid?,
         {:ok, device} <- Ash.Changeset.fetch_argument(changeset, :device),
         {:ok, container} <- Ash.Changeset.fetch_argument(changeset, :container),
         {:ok, container} <- Ash.load(container, [:networks], tenant: tenant) do
      network_options = Ash.Changeset.get_argument(changeset, :network_options) || []
      container_network_ids = MapSet.new(container.networks, &to_string(&1.id))

      case Enum.find(network_options, &invalid_network?(&1, container_network_ids)) do
        nil ->
          inputs = Enum.map(network_options, &Map.put(&1, :device_id, device.id))

          Ash.Changeset.manage_relationship(changeset, :network_options, inputs,
            on_no_match: :create,
            on_match: :ignore,
            on_lookup: :ignore
          )

        invalid_option ->
          Ash.Changeset.add_error(changeset,
            field: :network_options,
            message:
              "network #{inspect(config_value(invalid_option, :network_id))} is not attached to the container"
          )
      end
    else
      {:error, error} -> Ash.Changeset.add_error(changeset, error)
      _ -> changeset
    end
  end

  defp invalid_network?(network_option, container_network_ids) do
    network_id = config_value(network_option, :network_id)

    is_nil(network_id) or
      not MapSet.member?(container_network_ids, to_string(network_id))
  end

  defp config_value(config, key) when is_map(config) do
    Map.get(config, key, Map.get(config, Atom.to_string(key)))
  end

  defp config_value(_config, _key), do: nil
end
