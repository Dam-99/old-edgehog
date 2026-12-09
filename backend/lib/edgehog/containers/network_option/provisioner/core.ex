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

defmodule Edgehog.Containers.NetworkOption.Provisioner.Core do
  @moduledoc """
  The module describing the Core functions required by the network option
  provisioner.

  Provisioning a network option means sending a `CreateNetworkOptionsRequest`
  to the device. Readiness is reported by the device through the
  `AvailableNetworkOptions` interface.
  """
  use Edgehog.Provisioner.Core

  alias Edgehog.Astarte.Device.AvailableNetworkOptions.NetworkOptionStatus
  alias Edgehog.Containers.NetworkOption.Provisioner.Audit
  alias Edgehog.Devices

  @impl Edgehog.Provisioner.Core.Behaviour
  def ready?(%{state: state}), do: state in [:available, :unavailable]

  @impl Edgehog.Provisioner.Core.Behaviour
  def topic(%{id: id}), do: "ready:network_options:#{id}"
  def topic(id), do: "ready:network_options:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def subscribe_topic(%{id: id}), do: "network_options:#{id}"
  def subscribe_topic(id), do: "network_options:#{id}"

  @impl Edgehog.Provisioner.Core.Behaviour
  def name(%{id: id}),
    do: {:via, Registry, {Edgehog.Containers.NetworkOption.Provisioner.Registry, id}}

  @impl Edgehog.Provisioner.Core.Behaviour
  def send_to_device(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)
    deployment = Keyword.fetch!(opts, :deployment)

    with {:ok, resource} <- Ash.load(resource, [:container_deployment, :device], tenant: tenant),
         {:ok, device} <- Map.fetch(resource, :device),
         {:ok, device} <-
           Devices.send_create_network_options_request(device, resource, deployment,
             tenant: tenant
           ) do
      Audit.sent_to_device(resource, device, tenant)
    end
  end

  @impl Edgehog.Provisioner.Core.Behaviour
  def reconcile(resource, opts) do
    tenant = Keyword.fetch!(opts, :tenant)

    with {:ok, resource} <-
           Ash.load(resource, [device: [:available_network_options]], tenant: tenant),
         {:ok, device} <- Map.fetch(resource, :device),
         {:ok, available_resources} <- Map.fetch(device, :available_network_options) do
      available_resources
      |> Enum.find(:not_found, &(&1.id == resource.id))
      |> maybe_update(resource, tenant)
    end
  end

  defp maybe_update(%NetworkOptionStatus{status: :present}, resource, tenant) do
    mark(resource, :mark_as_available, tenant)
  end

  defp maybe_update(%NetworkOptionStatus{status: :error}, resource, tenant) do
    mark(resource, :mark_as_unavailable, tenant)
  end

  defp maybe_update(_other, _resource, _tenant), do: :not_found

  defp mark(resource, action, tenant) do
    resource
    |> Ash.Changeset.for_update(action)
    |> Ash.update(tenant: tenant)
  end
end
