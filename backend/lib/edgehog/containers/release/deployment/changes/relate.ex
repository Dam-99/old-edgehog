#
# This file is part of Edgehog.
#
# Copyright 2025-2026 SECO Mind Srl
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

defmodule Edgehog.Containers.Release.Deployment.Changes.Relate do
  @moduledoc """
  Relates a deployment to underlying container deployments, by creating a deep
  copy of the release and its underlying container resources when deployed.
  """
  use Ash.Resource.Change

  alias Edgehog.Containers.Release
  alias Edgehog.Devices.Device

  @impl Ash.Resource.Change
  def change(%{valid?: false} = changeset, _opts, _context), do: changeset

  def change(changeset, _opts, %{tenant: tenant}) do
    deployment = changeset.data

    device_id = Ash.Changeset.get_argument(changeset, :device_id)
    release_id = Ash.Changeset.get_attribute(changeset, :release_id)
    configs = Ash.Changeset.get_argument(changeset, :configs)

    release =
      Ash.get!(Release, release_id,
        load: [containers: [:networks, :file_mounts, secret_refs: [:secret]]],
        tenant: tenant
      )

    device = Ash.get!(Device, device_id, tenant: tenant)

    case copy_release(release, tenant) do
      {:ok, copied_release} ->
        remapped_configs = remap_configs(configs, release.containers, copied_release.containers)

        inputs =
          Enum.map(copied_release.containers, fn container ->
            container_deployment_input(container, device, deployment, remapped_configs)
          end)

        changeset
        |> Ash.Changeset.force_change_attribute(:release_id, copied_release.id)
        |> Ash.Changeset.manage_relationship(:container_deployments, inputs,
          on_no_match: {:create, :deploy},
          on_match: :ignore,
          on_lookup: {:relate, :create},
          use_identities: [:container_instance]
        )

      {:error, error} ->
        Ash.Changeset.add_error(changeset, error)
    end
  end

  defp copy_release(release, tenant) do
    Release
    |> Ash.Changeset.for_create(:copy, %{release: release}, tenant: tenant)
    |> Ash.create(
      load: [containers: [:networks, :file_mounts, secret_refs: [:secret]]],
      tenant: tenant
    )
  end

  defp remap_configs(configs, orig_containers, copied_containers) do
    copied_by_source_id =
      Map.new(copied_containers, fn copied ->
        {to_string(copied.source_container_id || copied.id), copied}
      end)

    container_map = build_container_map(orig_containers, copied_by_source_id)
    file_mount_map = build_file_mount_map(orig_containers, container_map)
    network_map = build_network_map(orig_containers, container_map)

    Enum.map(configs || [], fn entry ->
      remap_config_entry(entry, container_map, file_mount_map, network_map)
    end)
  end

  defp build_container_map(orig_containers, copied_by_source_id) do
    Map.new(orig_containers, fn orig ->
      orig_id = to_string(orig.id)
      {orig_id, Map.fetch!(copied_by_source_id, orig_id)}
    end)
  end

  defp build_file_mount_map(orig_containers, container_map) do
    Enum.reduce(orig_containers, %{}, fn orig, acc ->
      copied = Map.fetch!(container_map, to_string(orig.id))
      copied_mounts_by_mp = Map.new(copied.file_mounts || [], &{&1.mountpoint, &1.id})

      Enum.reduce(orig.file_mounts || [], acc, fn file_mount, inner_acc ->
        copied_mount_id = Map.fetch!(copied_mounts_by_mp, file_mount.mountpoint)

        Map.put(inner_acc, to_string(file_mount.id), copied_mount_id)
      end)
    end)
  end

  defp build_network_map(orig_containers, container_map) do
    Enum.reduce(orig_containers, %{}, fn orig, acc ->
      copied = Map.fetch!(container_map, to_string(orig.id))

      copied_networks_by_source_id =
        Map.new(copied.networks || [], &{to_string(&1.source_network_id || &1.id), &1.id})

      Enum.reduce(orig.networks || [], acc, fn network, inner_acc ->
        copied_network_id =
          Map.fetch!(copied_networks_by_source_id, to_string(network.id))

        Map.put(inner_acc, to_string(network.id), copied_network_id)
      end)
    end)
  end

  defp remap_config_entry(entry, container_map, file_mount_map, network_map) do
    case Map.fetch(container_map, to_string(config_value(entry, :container_id))) do
      {:ok, copied_container} ->
        file_binds =
          entry
          |> config_value(:file_binds)
          |> List.wrap()
          |> Enum.map(&remap_file_bind(&1, file_mount_map))

        network_options =
          entry
          |> config_value(:network_options)
          |> List.wrap()
          |> Enum.map(&remap_network_option(&1, network_map))

        entry
        |> Map.put(:container_id, copied_container.id)
        |> Map.put(:file_binds, file_binds)
        |> Map.put(:network_options, network_options)

      :error ->
        entry
    end
  end

  defp remap_file_bind(bind, file_mount_map) do
    orig_fm_id = to_string(config_value(bind, :file_mount_id))

    case Map.fetch(file_mount_map, orig_fm_id) do
      {:ok, copied_fm_id} -> Map.put(bind, :file_mount_id, copied_fm_id)
      :error -> bind
    end
  end

  defp remap_network_option(network_option, network_map) do
    orig_network_id = to_string(config_value(network_option, :network_id))

    case Map.fetch(network_map, orig_network_id) do
      {:ok, copied_network_id} -> Map.put(network_option, :network_id, copied_network_id)
      :error -> network_option
    end
  end

  defp container_deployment_input(container, device, deployment, configs) do
    container_id = to_string(container.id)

    config =
      Enum.find(configs, %{}, fn entry ->
        to_string(config_value(entry, :container_id)) == container_id
      end)

    %{
      container: container,
      container_id: container.id,
      device: device,
      device_id: device.id,
      deployment: deployment,
      env: config_value(config, :env),
      env_strategy: config_value(config, :env_strategy),
      file_binds: config_value(config, :file_binds) || [],
      env_files: config_value(config, :env_files) || [],
      network_options: config_value(config, :network_options) || []
    }
  end

  defp config_value(config, key) when is_map(config) and is_atom(key) do
    Map.get(config, key, Map.get(config, Atom.to_string(key)))
  end

  defp config_value(_config, _key), do: nil
end
