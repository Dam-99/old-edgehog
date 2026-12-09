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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeysTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers
  alias Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeys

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
    key_id = String.duplicate("a", 64)
    topic = AvailablePublicKeys.topic(device.id, key_id)
    assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

    for {raw_status, expected_status} <- [
          {"Present", :present},
          {"Missing", :missing},
          {"Error", :error},
          {nil, :unset}
        ] do
      event = %{path: "/#{key_id}/status", value: raw_status}

      assert :ok = AvailablePublicKeys.handle_event(event, [], context)

      assert_receive {:public_key_status_updated, payload}
      assert payload.device_id == device.id
      assert payload.astarte_device_id == device.device_id
      assert payload.key_id == key_id
      assert payload.status == expected_status
      assert payload.tenant_id == tenant.tenant_id
    end
  end

  test "registers a device-reported public key only when status is Present", %{
    tenant: tenant,
    context: context
  } do
    missing_key_id = String.duplicate("b", 64)

    for status <- ["Missing", "Error", nil] do
      event = %{path: "/#{missing_key_id}/status", value: status}
      assert :ok = AvailablePublicKeys.handle_event(event, [], context)

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.fetch_public_key_by_fingerprint(missing_key_id, tenant: tenant)
    end

    present_key_id = String.duplicate("c", 64)
    present_event = %{path: "/#{present_key_id}/status", value: "Present"}

    assert :ok = AvailablePublicKeys.handle_event(present_event, [], context)

    assert {:ok, created} =
             Containers.fetch_public_key_by_fingerprint(present_key_id, tenant: tenant)

    assert created.fingerprint == present_key_id
    assert created.label == nil
    assert created.pem == nil

    # Idempotent on repeat Present events
    assert :ok = AvailablePublicKeys.handle_event(present_event, [], context)

    assert {:ok, reloaded} =
             Containers.fetch_public_key_by_fingerprint(present_key_id, tenant: tenant)

    assert reloaded.id == created.id
  end

  test "preserves an existing cloud-created public key when Present is received", %{
    tenant: tenant,
    context: context
  } do
    cloud_key = public_key_fixture(tenant: tenant, label: "release-key")
    event = %{path: "/#{cloud_key.fingerprint}/status", value: "Present"}

    assert :ok = AvailablePublicKeys.handle_event(event, [], context)

    assert {:ok, reloaded} =
             Containers.fetch_public_key_by_fingerprint(cloud_key.fingerprint, tenant: tenant)

    assert reloaded.id == cloud_key.id
    assert reloaded.label == cloud_key.label
    assert reloaded.pem == cloud_key.pem
  end

  test "returns errors on invalid paths, empty key_id, unknown status, or unknown device", %{
    context: context
  } do
    assert {:error, :invalid_event_path} =
             AvailablePublicKeys.handle_event(%{path: "/invalid", value: "Present"}, [], context)

    assert {:error, :invalid_event_path} =
             AvailablePublicKeys.handle_event(%{path: "//status", value: "Present"}, [], context)

    assert {:error, :invalid_status} =
             AvailablePublicKeys.handle_event(
               %{path: "/abc/status", value: "UnknownStatus"},
               [],
               context
             )

    unknown_device_context = Map.put(context, :device_id, "unknown-device-id")

    assert {:error, %Ash.Error.Invalid{}} =
             AvailablePublicKeys.handle_event(
               %{path: "/abc/status", value: "Present"},
               [],
               unknown_device_context
             )
  end
end
