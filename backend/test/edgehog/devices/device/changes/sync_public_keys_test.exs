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

defmodule Edgehog.Devices.Device.Changes.SyncPublicKeysTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.AvailablePublicKeys
  alias Edgehog.Astarte.Device.AvailablePublicKeys.PublicKeyStatus
  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.PublicKey, as: AstartePublicKey
  alias Edgehog.Audit.Event
  alias Edgehog.Config
  alias Edgehog.Containers
  alias Edgehog.Containers.PublicKey
  alias Edgehog.Containers.PublicKey.Fingerprint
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

  defp warning_events(tenant) do
    Event
    |> Ash.read!(tenant: tenant)
    |> Enum.filter(&(&1.log_level == :warning))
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

  describe "SyncPublicKeys on from_device_connected_event" do
    test "sends absent, :missing, and :error user-defined keys and skips :present, device-only, and in_deletion keys",
         %{tenant: tenant, realm: realm} do
      present_key = public_key_fixture(tenant: tenant, label: "present-key")
      absent_key = public_key_fixture(tenant: tenant, label: "absent-key")
      missing_key = public_key_fixture(tenant: tenant, label: "missing-key")
      errored_key = public_key_fixture(tenant: tenant, label: "errored-key")

      deleting_key = public_key_fixture(tenant: tenant, label: "deleting-key")
      Ash.Seed.update!(deleting_key, %{in_deletion: true}, tenant: tenant)

      {:ok, _device_stub} =
        "b"
        |> String.duplicate(64)
        |> Containers.register_device_public_key(tenant: tenant)

      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:ok,
         [
           %PublicKeyStatus{id: present_key.fingerprint, status: :present},
           %PublicKeyStatus{id: missing_key.fingerprint, status: :missing},
           %PublicKeyStatus{id: errored_key.fingerprint, status: :error}
         ]}
      end)

      expected_sends =
        Map.new([absent_key, missing_key, errored_key], fn key ->
          {:ok, der} = Fingerprint.der_from_pem(key.pem)
          {key.fingerprint, der}
        end)

      test_pid = self()

      expect(AstartePublicKey, :set, 3, fn _client, ^expected_device_id, fp, der ->
        send(test_pid, {:sent_public_key, fp, der})
        :ok
      end)

      assert {:ok, connected} = connect_device(realm, tenant, device.device_id)
      assert connected.id == device.id

      received =
        for _ <- 1..3, into: %{} do
          assert_receive {:sent_public_key, fp, der}
          {fp, der}
        end

      assert received == expected_sends
    end

    test "syncs a device-reported stub after it is upgraded via user :create", %{
      tenant: tenant,
      realm: realm
    } do
      pem = x509_certificate_pem_fixture()
      {:ok, fp} = Fingerprint.from_pem(pem)
      {:ok, der} = Fingerprint.der_from_pem(pem)
      {:ok, _stub} = Containers.register_device_public_key(fp, tenant: tenant)

      assert {:ok, _upgraded} =
               Ash.create(PublicKey, %{label: "upgraded", pem: pem}, tenant: tenant)

      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:ok, []}
      end)

      expect(AstartePublicKey, :set, fn _client, ^expected_device_id, ^fp, ^der -> :ok end)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
    end

    test "makes no Astarte calls when the tenant has no active user-defined public keys", %{
      tenant: tenant,
      realm: realm
    } do
      {:ok, _stub} =
        "c"
        |> String.duplicate(64)
        |> Containers.register_device_public_key(tenant: tenant)

      deleting_key = public_key_fixture(tenant: tenant, label: "deleting-only")
      Ash.Seed.update!(deleting_key, %{in_deletion: true}, tenant: tenant)

      other_tenant = tenant_fixture()
      _other_key = public_key_fixture(tenant: other_tenant, label: "other-tenant-key")

      device = initialized_device(realm, tenant)

      reject(&DeviceStatus.get/2)
      reject(&AvailablePublicKeys.get/2)
      reject(&AstartePublicKey.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
    end

    test "skips sync when device lacks the :public_keys capability", %{
      tenant: tenant,
      realm: realm
    } do
      _key = public_key_fixture(tenant: tenant)
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture(introspection: %{})}
      end)

      reject(&AvailablePublicKeys.get/2)
      reject(&AstartePublicKey.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
    end

    test "handles AvailablePublicKeys fetch failure gracefully and audits a warning", %{
      tenant: tenant,
      realm: realm
    } do
      _key = public_key_fixture(tenant: tenant)
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:error, :timeout}
      end)

      reject(&AstartePublicKey.set/4)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)
      assert [event] = warning_events(tenant)
      assert event.message =~ expected_device_id
    end

    test "continues syncing remaining keys and audits warnings when send fails", %{
      tenant: tenant,
      realm: realm
    } do
      key1 = public_key_fixture(tenant: tenant, label: "key-1")
      key2 = public_key_fixture(tenant: tenant, label: "key-2")
      device = initialized_device(realm, tenant)
      expected_device_id = device.device_id

      expect(DeviceStatus, :get, fn _client, ^expected_device_id ->
        {:ok, device_status_fixture()}
      end)

      expect(AvailablePublicKeys, :get, fn _client, ^expected_device_id ->
        {:ok, []}
      end)

      fp1 = key1.fingerprint
      fp2 = key2.fingerprint

      expect(AstartePublicKey, :set, 2, fn _client, ^expected_device_id, fp, _der ->
        if fp == fp1, do: {:error, %AstarteAPIError{status: 500, response: "boom"}}, else: :ok
      end)

      assert {:ok, _device} = connect_device(realm, tenant, device.device_id)

      assert [event] = warning_events(tenant)
      assert event.metadata["fingerprint"] == fp1
      refute event.metadata["fingerprint"] == fp2
    end
  end
end
