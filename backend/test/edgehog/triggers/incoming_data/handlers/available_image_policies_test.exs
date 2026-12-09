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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableImagePoliciesTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Triggers.IncomingData.Handlers.AvailableImagePolicies

  setup do
    tenant = tenant_fixture()
    realm = realm_fixture(tenant: tenant)
    device = device_fixture(realm_id: realm.id, tenant: tenant)

    context = %{
      realm_id: realm.id,
      device_id: device.device_id,
      tenant: tenant
    }

    %{tenant: tenant, realm: realm, device: device, context: context}
  end

  test "broadcasts status updates on Edgehog.PubSub across Present, Missing, Error, and unset", %{
    tenant: tenant,
    device: device,
    context: context
  } do
    registry_id = String.duplicate("c", 64)
    topic = AvailableImagePolicies.topic(device.id, registry_id)
    assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

    for {raw_status, expected_status} <- [
          {"Present", :present},
          {"Missing", :missing},
          {"Error", :error},
          {nil, :unset}
        ] do
      event = %{path: "/#{registry_id}/status", value: raw_status}

      assert :ok = AvailableImagePolicies.handle_event(event, [], context)

      assert_receive {:image_policy_status_updated, payload}
      assert payload.device_id == device.id
      assert payload.astarte_device_id == device.device_id
      assert payload.registry_id == registry_id
      assert payload.status == expected_status
      assert payload.tenant_id == tenant.tenant_id
    end
  end

  test "returns errors on invalid paths, empty registry_id, unknown status, or unknown device", %{
    context: context
  } do
    assert {:error, :invalid_event_path} =
             AvailableImagePolicies.handle_event(
               %{path: "/invalid", value: "Present"},
               [],
               context
             )

    assert {:error, :invalid_event_path} =
             AvailableImagePolicies.handle_event(
               %{path: "//status", value: "Present"},
               [],
               context
             )

    assert {:error, :invalid_status} =
             AvailableImagePolicies.handle_event(
               %{path: "/abc/status", value: "Invalid"},
               [],
               context
             )

    unknown_device_context = Map.put(context, :device_id, "unknown-device-id")

    assert {:error, %Ash.Error.Invalid{}} =
             AvailableImagePolicies.handle_event(
               %{path: "/abc/status", value: "Present"},
               [],
               unknown_device_context
             )
  end
end
