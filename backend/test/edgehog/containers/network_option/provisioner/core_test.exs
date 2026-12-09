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

defmodule Edgehog.Containers.NetworkOption.Provisioner.CoreTest do
  @moduledoc """
  Tests for the network option provisioner Core.
  """

  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.AvailableNetworkOptions
  alias Edgehog.Astarte.Device.AvailableNetworkOptions.NetworkOptionStatus
  alias Edgehog.Astarte.Device.CreateNetworkOptionsRequest
  alias Edgehog.Containers.NetworkOption.Provisioner.Core

  describe "network option provisioner Core" do
    setup do
      tenant = tenant_fixture()
      device = device_fixture(tenant: tenant)

      device =
        device
        |> Ash.Changeset.for_update(:from_device_status, %{
          online: true,
          last_connection: DateTime.now!("Etc/UTC"),
          last_disconnection: DateTime.now!("Etc/UTC")
        })
        |> Ash.update!(tenant: tenant)

      deployment = deployment_fixture(tenant: tenant, device_id: device.id)
      container = container_fixture(tenant: tenant)
      network = network_fixture(tenant: tenant)

      container_deployment =
        container_deployment_fixture(
          tenant: tenant,
          device_id: device.id,
          container_id: container.id
        )

      network_option =
        network_option_fixture(
          tenant: tenant,
          container_deployment: container_deployment,
          network: network,
          ipv4_address: "10.0.0.2/24"
        )

      %{
        tenant: tenant,
        device: device,
        deployment: deployment,
        container: container,
        network: network,
        container_deployment: container_deployment,
        network_option: network_option
      }
    end

    test "ready?/1 returns true when the state is a ready one", _context do
      assert Core.ready?(%{state: :available})
      assert Core.ready?(%{state: :unavailable})
    end

    test "ready?/1 returns false when the state is not a ready one", _context do
      refute Core.ready?(%{state: :created})
      refute Core.ready?(%{state: :sent})
      refute Core.ready?(%{state: :error})
    end

    test "topic/1 returns the topic on which readiness is broadcast", _context do
      assert Core.topic(%{id: "network-option-id"}) == "ready:network_options:network-option-id"
      assert Core.topic("network-option-id") == "ready:network_options:network-option-id"
    end

    test "subscribe_topic/1 returns the topic the provisioner subscribes to", _context do
      assert Core.subscribe_topic(%{id: "network-option-id"}) ==
               "network_options:network-option-id"

      assert Core.subscribe_topic("network-option-id") == "network_options:network-option-id"
    end

    test "name/1 returns the via tuple used to register the provisioner", _context do
      assert Core.name(%{id: "network-option-id"}) ==
               {:via, Registry,
                {Edgehog.Containers.NetworkOption.Provisioner.Registry, "network-option-id"}}
    end

    test "send_to_device/2 sends the network option request", context do
      %{
        tenant: tenant,
        deployment: deployment,
        container: container,
        network: network,
        network_option: network_option
      } = context

      expect(CreateNetworkOptionsRequest, :send_create_network_options_request, fn _client,
                                                                                   _device_id,
                                                                                   data ->
        assert data.id == network_option.id
        assert data.deploymentId == deployment.id
        assert data.containerId == container.id
        assert data.networkId == network.id
        assert data.ipv4Address == "10.0.0.2/24"
        assert data.gateway == nil

        :ok
      end)

      assert :ok == Core.send_to_device(network_option, tenant: tenant, deployment: deployment)
    end

    test "reconcile/2 marks the network option as available when the device reports it as Present",
         context do
      %{tenant: tenant, device: device, network_option: network_option} = context
      device_id = device.device_id

      expect(AvailableNetworkOptions, :get, fn _client, ^device_id ->
        {:ok, [%NetworkOptionStatus{id: network_option.id, status: :present}]}
      end)

      assert {:ok, updated} = Core.reconcile(network_option, tenant: tenant)
      assert updated.id == network_option.id
      assert updated.state == :available
    end

    test "reconcile/2 marks the network option as unavailable when the device reports an Error",
         context do
      %{tenant: tenant, device: device, network_option: network_option} = context
      device_id = device.device_id

      expect(AvailableNetworkOptions, :get, fn _client, ^device_id ->
        {:ok, [%NetworkOptionStatus{id: network_option.id, status: :error}]}
      end)

      assert {:ok, updated} = Core.reconcile(network_option, tenant: tenant)
      assert updated.id == network_option.id
      assert updated.state == :unavailable
    end

    test "reconcile/2 returns :not_found when the device does not report the network option",
         context do
      %{tenant: tenant, device: device, network_option: network_option} = context
      device_id = device.device_id

      expect(AvailableNetworkOptions, :get, fn _client, ^device_id ->
        {:ok, []}
      end)

      assert :not_found == Core.reconcile(network_option, tenant: tenant)
    end
  end
end
