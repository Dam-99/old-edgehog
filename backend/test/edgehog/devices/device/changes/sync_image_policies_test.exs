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

defmodule Edgehog.Devices.Device.Changes.SyncImagePoliciesTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.AvailableImagePolicies
  alias Edgehog.Astarte.Device.AvailableImagePolicies.ImagePolicyStatus
  alias Edgehog.Astarte.Device.AvailablePublicKeys
  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.ImagePolicy, as: AstarteImagePolicy
  alias Edgehog.Astarte.Device.ImagePolicy.RequestData
  alias Edgehog.Astarte.Device.PublicKey, as: AstartePublicKey
  alias Edgehog.Audit.Event
  alias Edgehog.Config
  alias Edgehog.Containers.Reconciler
  alias Edgehog.Containers.Release.Deployment.Starter
  alias Edgehog.Devices.Device
  alias Edgehog.Error.AstarteAPIError

  setup do
    stub(Reconciler, :register_device, fn _device, _tenant -> :ok end)
    stub(Starter, :cook, fn _device, _opts -> {:ok, :mock_pid} end)
    stub(Config, :audit_log_events?, fn -> false end)
    stub(Config, :audit_store_events?, fn -> true end)

    tenant = tenant_fixture()
    realm = realm_fixture(tenant: tenant)

    %{tenant: tenant, realm: realm}
  end

  defp connect_device(realm, tenant, device_id) do
    params = %{realm_id: realm.id, device_id: device_id, timestamp: DateTime.utc_now()}

    Device
    |> Ash.Changeset.for_create(:from_device_connected_event, params, tenant: tenant)
    |> Ash.create()
  end

  defp initialized_device(realm, tenant) do
    now = DateTime.truncate(DateTime.utc_now(), :second)

    device_fixture(
      realm_id: realm.id,
      online: false,
      last_connection: DateTime.add(now, -60, :second),
      last_disconnection: DateTime.add(now, -30, :second),
      last_seen_ip: "198.51.100.25",
      tenant: tenant
    )
  end

  defp warning_events(tenant) do
    Event
    |> Ash.read!(tenant: tenant)
    |> Enum.filter(&(&1.log_level == :warning))
  end

  describe "SyncImagePolicies on from_device_connected_event" do
    test "sends absent, :missing, and :error policies while skipping :present, non-user, and in_deletion policies",
         %{tenant: tenant, realm: realm} do
      key = public_key_fixture(tenant: tenant, label: "signing-key")

      present_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/present", type: :reject)

      absent_policy =
        image_policy_fixture(
          tenant: tenant,
          repository: "quay.io/absent",
          type: :signed_by,
          public_key_id: key.id
        )

      missing_policy =
        image_policy_fixture(tenant: tenant, repository: "ghcr.io/missing", type: :reject)

      errored_policy =
        image_policy_fixture(tenant: tenant, repository: "gcr.io/errored", type: :reject)

      deleting_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/deleting", type: :reject)

      Ash.Seed.update!(deleting_policy, %{in_deletion: true}, tenant: tenant)

      non_user_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/device", type: :reject)

      Ash.Seed.update!(non_user_policy, %{user_defined: false}, tenant: tenant)

      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      stub(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:ok, [%{id: key.fingerprint, status: :present}]}
      end)

      expect(AvailableImagePolicies, :get, fn _client, ^expected_device_id ->
        {:ok,
         [
           %ImagePolicyStatus{id: present_policy.registry_id, status: :present},
           %ImagePolicyStatus{id: missing_policy.registry_id, status: :missing},
           %ImagePolicyStatus{id: errored_policy.registry_id, status: :error}
         ]}
      end)

      test_pid = self()

      expect(AstarteImagePolicy, :set, 3, fn _client,
                                             ^expected_device_id,
                                             %RequestData{} = data,
                                             [unset_key_id?: false] ->
        send(test_pid, {:sent_policy, data})
        :ok
      end)

      assert {:ok, connected} = connect_device(realm, tenant, device.device_id)
      assert connected.id == device.id

      sent_by_id =
        for _ <- 1..3, into: %{} do
          assert_receive {:sent_policy, data}
          {data.registry_id, data}
        end

      expected_ids =
        MapSet.new([
          absent_policy.registry_id,
          missing_policy.registry_id,
          errored_policy.registry_id
        ])

      assert sent_by_id |> Map.keys() |> MapSet.new() == expected_ids

      assert sent_by_id[absent_policy.registry_id].type == :signed_by
      assert sent_by_id[absent_policy.registry_id].key_id == key.fingerprint
      assert sent_by_id[missing_policy.registry_id].type == :reject
      assert is_nil(sent_by_id[missing_policy.registry_id].key_id)
    end

    test "syncs public keys before signed_by image policies on connect", %{
      tenant: tenant,
      realm: realm
    } do
      key = public_key_fixture(tenant: tenant, label: "ordered-key")

      policy =
        image_policy_fixture(
          tenant: tenant,
          repository: "quay.io/ordered",
          type: :signed_by,
          public_key_id: key.id
        )

      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id
      expected_fp = key.fingerprint
      expected_registry_id = policy.registry_id
      test_pid = self()

      stub(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:ok, []}
      end)

      expect(AvailableImagePolicies, :get, fn _client, ^expected_device_id ->
        {:ok, []}
      end)

      expect(AstartePublicKey, :set, fn _client, ^expected_device_id, ^expected_fp, _der ->
        send(test_pid, {:step, :public_key})
        :ok
      end)

      expect(AstarteImagePolicy, :set, fn _client,
                                          ^expected_device_id,
                                          %RequestData{registry_id: ^expected_registry_id},
                                          [unset_key_id?: false] ->
        send(test_pid, {:step, :image_policy})
        :ok
      end)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
      assert_receive {:step, first}
      assert_receive {:step, second}
      assert [first, second] == [:public_key, :image_policy]
    end

    test "makes no Astarte image policy calls when tenant has no active user-defined policies", %{
      tenant: tenant,
      realm: realm
    } do
      deleting_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/deleting", type: :reject)

      Ash.Seed.update!(deleting_policy, %{in_deletion: true}, tenant: tenant)

      non_user_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/device", type: :reject)

      Ash.Seed.update!(non_user_policy, %{user_defined: false}, tenant: tenant)

      other_tenant = tenant_fixture()
      _other_policy = image_policy_fixture(tenant: other_tenant, type: :reject)

      device = initialized_device(realm, tenant)

      reject(&DeviceStatus.get/2)
      reject(&AvailableImagePolicies.get/2)
      reject(&AstarteImagePolicy.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
    end

    test "skips image policy sync when device lacks the :image_policies capability", %{
      tenant: tenant,
      realm: realm
    } do
      _policy = image_policy_fixture(tenant: tenant, repository: "docker.io/app", type: :reject)
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture(introspection: %{})}
      end)

      reject(&AvailableImagePolicies.get/2)
      reject(&AstarteImagePolicy.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
    end

    test "handles AvailableImagePolicies fetch failure gracefully and audits a warning", %{
      tenant: tenant,
      realm: realm
    } do
      _policy = image_policy_fixture(tenant: tenant, repository: "docker.io/app", type: :reject)
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailableImagePolicies, :get, fn _client, ^expected_device_id ->
        {:error, :timeout}
      end)

      reject(&AstarteImagePolicy.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
      assert [event] = warning_events(tenant)
      assert event.message =~ expected_device_id
    end

    test "continues syncing remaining policies and audits warnings when send fails", %{
      tenant: tenant,
      realm: realm
    } do
      policy1 = image_policy_fixture(tenant: tenant, repository: "docker.io/one", type: :reject)
      policy2 = image_policy_fixture(tenant: tenant, repository: "docker.io/two", type: :reject)
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailableImagePolicies, :get, fn _client, ^expected_device_id ->
        {:ok, []}
      end)

      reg1 = policy1.registry_id
      reg2 = policy2.registry_id

      expect(AstarteImagePolicy, :set, 2, fn _client,
                                             ^expected_device_id,
                                             %RequestData{registry_id: reg},
                                             [unset_key_id?: false] ->
        if reg == reg1, do: {:error, %AstarteAPIError{status: 500, response: "boom"}}, else: :ok
      end)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)

      assert [event] = warning_events(tenant)
      assert event.metadata["registry_id"] == reg1
      refute event.metadata["registry_id"] == reg2
    end
  end
end
