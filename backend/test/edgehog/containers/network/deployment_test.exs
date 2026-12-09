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

defmodule Edgehog.Containers.Network.DeploymentTest do
  @moduledoc false
  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers
  alias Edgehog.Containers.Network
  alias Edgehog.Triggers.IncomingData.Handlers.AvailableNetworks

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)
    deployment = network_deployment_fixture(tenant: tenant, device_id: device.id)

    context = %{
      tenant: tenant,
      realm_id: device.realm_id,
      device_id: device.device_id
    }

    %{tenant: tenant, device: device, deployment: deployment, trigger_context: context}
  end

  describe "Network deployment properties" do
    test "updates network status from Astarte trigger", %{
      tenant: tenant,
      deployment: deployment,
      trigger_context: context
    } do
      for {raw_status, expected_status} <- [
            {"Received", :received},
            {"Receive", :received},
            {"Missing", :missing},
            {"Present", :present},
            {"Error", :error}
          ] do
        event = %{
          path: "/#{deployment.network_id}/status",
          value: raw_status
        }

        assert {:ok, _updated} = AvailableNetworks.handle_event(event, [], context)

        saved = Ash.get!(Network.Deployment, deployment.id, tenant: tenant)
        assert saved.status == expected_status
      end
    end

    test "returns error for unsupported network status", %{
      deployment: deployment,
      trigger_context: context
    } do
      event = %{
        path: "/#{deployment.network_id}/status",
        value: "Unsupported"
      }

      assert {:error, :unsupported_status} ==
               AvailableNetworks.handle_event(event, [], context)
    end

    test "updates statusIpam properties from Astarte trigger", %{
      tenant: tenant,
      deployment: deployment,
      trigger_context: context
    } do
      network_id = deployment.network_id

      events = [
        %{path: "/#{network_id}/statusIpam/subnets/key", value: ["172.18.0.0/16"]},
        %{path: "/#{network_id}/statusIpam/subnets/ipsInUse", value: [2]},
        %{path: "/#{network_id}/statusIpam/subnets/dynamicIpsAvailable", value: ["65532"]}
      ]

      for event <- events do
        assert {:ok, _updated} = AvailableNetworks.handle_event(event, [], context)
      end

      saved = Ash.get!(Network.Deployment, deployment.id, tenant: tenant)
      assert saved.status_ipam_subnets == ["172.18.0.0/16"]
      assert saved.status_ipam_ips_in_use == [2]
      assert saved.status_ipam_dynamic_ips_available == [65_532]
    end

    test "updates ipam config properties from Astarte trigger", %{
      tenant: tenant,
      deployment: deployment,
      trigger_context: context
    } do
      network_id = deployment.network_id

      events = [
        %{path: "/#{network_id}/ipam/config/subnets", value: ["172.18.0.0/16"]},
        %{path: "/#{network_id}/ipam/config/ipRanges", value: ["172.18.1.0/24"]},
        %{path: "/#{network_id}/ipam/config/gateways", value: ["172.18.0.1"]}
      ]

      for event <- events do
        assert {:ok, _updated} = AvailableNetworks.handle_event(event, [], context)
      end

      saved = Ash.get!(Network.Deployment, deployment.id, tenant: tenant)
      assert saved.ipam_config_subnets == ["172.18.0.0/16"]
      assert saved.ipam_config_ip_ranges == ["172.18.1.0/24"]
      assert saved.ipam_config_gateways == ["172.18.0.1"]
    end

    test "clears properties when Astarte unsets them", %{
      tenant: tenant,
      deployment: deployment,
      trigger_context: context
    } do
      event = %{path: "/#{deployment.network_id}/status", value: "Present"}
      assert {:ok, _} = AvailableNetworks.handle_event(event, [], context)

      unset_event = %{event | value: nil}
      assert {:ok, _} = AvailableNetworks.handle_event(unset_event, [], context)

      saved = Ash.get!(Network.Deployment, deployment.id, tenant: tenant)
      assert saved.status == nil
    end

    test "ignores property unsets when network deployment was already destroyed", %{
      tenant: tenant,
      deployment: deployment,
      trigger_context: context
    } do
      network_id = deployment.network_id
      Containers.destroy_network_deployment!(deployment, tenant: tenant)

      unset_event = %{path: "/#{network_id}/statusIpam/subnets/key", value: nil}
      assert :ok == AvailableNetworks.handle_event(unset_event, [], context)

      non_nil_event = %{path: "/#{network_id}/status", value: "Present"}
      assert {:error, _} = AvailableNetworks.handle_event(non_nil_event, [], context)
    end

    test "returns error for invalid event path", %{
      deployment: deployment,
      trigger_context: context
    } do
      event = %{path: "/#{deployment.network_id}/unknown/path", value: "foo"}

      assert {:error, :invalid_event_path} ==
               AvailableNetworks.handle_event(event, [], context)
    end
  end
end
