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

defmodule Edgehog.Containers.NetworkOption.ProvisionerTest do
  @moduledoc """
  Tests for the network option provisioner.
  """

  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Ecto.Adapters.SQL.Sandbox
  alias Edgehog.Astarte.Device.AvailableNetworkOptions
  alias Edgehog.Astarte.Device.AvailableNetworkOptions.NetworkOptionStatus
  alias Edgehog.Astarte.Device.CreateNetworkOptionsRequest
  alias Edgehog.Config
  alias Edgehog.Containers.NetworkOption.Provisioner

  describe "network option provisioner" do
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
          network: network
        )

      provisioner =
        Provisioner.start(
          tenant: tenant,
          resource: network_option,
          deployment: deployment,
          mode: :manual
        )

      provisioner =
        case provisioner do
          {:ok, pid} -> pid
          {:error, {:already_started, pid}} -> pid
        end

      ref = Process.monitor(provisioner)
      Sandbox.allow(Edgehog.Repo, self(), provisioner)

      %{
        tenant: tenant,
        device: device,
        deployment: deployment,
        container: container,
        network: network,
        network_option: network_option,
        provisioner: provisioner,
        provisioner_ref: ref
      }
    end

    test "sets up a network option on a device", context do
      %{
        tenant: tenant,
        deployment: deployment,
        container: container,
        network: network,
        network_option: network_option,
        provisioner: provisioner,
        provisioner_ref: ref
      } = context

      test_process = self()

      CreateNetworkOptionsRequest
      |> allow(test_process, provisioner)
      |> expect(:send_create_network_options_request, fn _client, _device_id, data ->
        assert data.id == network_option.id
        assert data.deploymentId == deployment.id
        assert data.containerId == container.id
        assert data.networkId == network.id

        network_option
        |> Ash.Changeset.for_update(:mark_as_available, %{})
        |> Ash.update!(tenant: tenant)

        :ok
      end)

      Provisioner.run(provisioner)

      assert_receive {:DOWN, ^ref, :process, ^provisioner, :normal}, 2000
    end

    test "emits :ready on the correct topic on provisioning completion", context do
      %{
        tenant: tenant,
        network_option: network_option,
        provisioner: provisioner
      } = context

      test_process = self()

      CreateNetworkOptionsRequest
      |> allow(test_process, provisioner)
      |> expect(:send_create_network_options_request, fn _client, _device_id, _data ->
        network_option
        |> Ash.Changeset.for_update(:mark_as_available, %{})
        |> Ash.update!(tenant: tenant)

        :ok
      end)

      ready_topic = "ready:network_options:#{network_option.id}"
      Phoenix.PubSub.subscribe(Edgehog.PubSub, ready_topic)

      Provisioner.run(provisioner)

      assert_receive {:ready, updated_network_option}, 2000
      assert updated_network_option.id == network_option.id
      assert updated_network_option.is_ready

      Phoenix.PubSub.unsubscribe(Edgehog.PubSub, ready_topic)
    end

    test "marks the network option as unavailable when the device reports an Error", context do
      %{
        tenant: tenant,
        device: device,
        network_option: network_option,
        provisioner: provisioner,
        provisioner_ref: ref
      } = context

      test_process = self()
      device_id = device.device_id

      Config
      |> allow(test_process, provisioner)
      |> stub(:message_min_timeout!, fn -> 0 end)

      CreateNetworkOptionsRequest
      |> allow(test_process, provisioner)
      |> expect(:send_create_network_options_request, fn _client, _device_id, _data -> :ok end)

      AvailableNetworkOptions
      |> allow(test_process, provisioner)
      |> expect(:get, fn _client, ^device_id ->
        {:ok, [%NetworkOptionStatus{id: network_option.id, status: :error}]}
      end)

      Provisioner.run(provisioner)

      assert_receive {:DOWN, ^ref, :process, ^provisioner, :normal}, 3000

      assert Ash.get!(Edgehog.Containers.NetworkOption, network_option.id, tenant: tenant).state ==
               :unavailable
    end
  end
end
