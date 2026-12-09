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

defmodule EdgehogWeb.Controllers.AstarteTriggerController.ImagePolicyTriggersTest do
  use EdgehogWeb.ConnCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures

  alias Edgehog.Containers
  alias Edgehog.Triggers.IncomingData.Handlers.AvailableImagePolicies
  alias Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeys
  alias Edgehog.Triggers.IncomingData.Handlers.ImagePolicyEvent
  alias Edgehog.Triggers.IncomingData.Handlers.PublicKeyEvent

  setup %{tenant: tenant} do
    cluster = cluster_fixture()
    realm = realm_fixture(cluster_id: cluster.id, tenant: tenant)
    device = device_fixture(realm_id: realm.id, tenant: tenant)

    {:ok, cluster: cluster, realm: realm, device: device}
  end

  describe "AvailablePublicKeys and PublicKeyEvent triggers" do
    test "AvailablePublicKeys broadcasts status updates and unset on Edgehog.PubSub", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      public_key = public_key_fixture(tenant: tenant)
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      topic = AvailablePublicKeys.topic(device.id, public_key.fingerprint)
      assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

      payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.AvailablePublicKeys",
          path: "/#{public_key.fingerprint}/status",
          value: "Present"
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, payload)
      |> response(200)

      assert_receive {:public_key_status_updated,
                      %{
                        device_id: device_id,
                        key_id: key_id,
                        status: :present,
                        tenant_id: tenant_id
                      }}

      assert device_id == device.id
      assert key_id == public_key.fingerprint
      assert tenant_id == tenant.tenant_id

      unset_payload = put_in(payload, [:event, :value], nil)

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, unset_payload)
      |> response(200)

      assert_receive {:public_key_status_updated, %{status: :unset}}
    end

    test "AvailablePublicKeys registers unknown device key on Present and ignores Missing", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)
      missing_key_id = String.duplicate("d", 64)

      missing_payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.AvailablePublicKeys",
          path: "/#{missing_key_id}/status",
          value: "Missing"
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, missing_payload)
      |> response(200)

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.fetch_public_key_by_fingerprint(missing_key_id, tenant: tenant)

      present_key_id = String.duplicate("e", 64)

      present_payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.AvailablePublicKeys",
          path: "/#{present_key_id}/status",
          value: "Present"
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, present_payload)
      |> response(200)

      assert {:ok, registered} =
               Containers.fetch_public_key_by_fingerprint(present_key_id, tenant: tenant)

      assert registered.fingerprint == present_key_id
      assert registered.label == nil
      assert registered.pem == nil
    end

    test "PublicKeyEvent broadcasts lifecycle events including omitted optional fields", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      key_id = String.duplicate("a", 64)
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      topic = PublicKeyEvent.topic(device.id, key_id)
      assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

      payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.PublicKeyEvent",
          path: "/#{key_id}",
          value: %{
            "status" => "Created",
            "message" => "Public key stored",
            "addInfo" => ["x509"]
          }
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, payload)
      |> response(200)

      assert_receive {:public_key_event,
                      %{
                        device_id: device_id,
                        key_id: ^key_id,
                        status: :created,
                        message: "Public key stored",
                        add_info: ["x509"]
                      }}

      assert device_id == device.id

      minimal_payload = put_in(payload, [:event, :value], %{"status" => "Error"})

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, minimal_payload)
      |> response(200)

      assert_receive {:public_key_event,
                      %{
                        status: :error,
                        message: "",
                        add_info: []
                      }}
    end

    test "PublicKeyEvent returns 422 when path, payload, or status is invalid", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)
      key_id = String.duplicate("9", 64)

      for {event_path, event_value} <- [
            {"/", %{"status" => "Created"}},
            {"/#{key_id}/extra", %{"status" => "Created"}},
            {"/#{key_id}", %{"message" => "missing status"}},
            {"/#{key_id}", %{"status" => "Removed"}}
          ] do
        payload = %{
          device_id: device.device_id,
          event: %{
            type: "incoming_data",
            interface: "io.edgehog.devicemanager.apps.PublicKeyEvent",
            path: event_path,
            value: event_value
          },
          timestamp: DateTime.to_iso8601(DateTime.utc_now())
        }

        conn
        |> put_req_header("astarte-realm", realm.name)
        |> post(path, payload)
        |> response(422)
      end
    end

    test "AvailablePublicKeys returns 422 for unknown device or empty key_id path", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      for {dev_id, event_path} <- [
            {"unknown-device", "/#{String.duplicate("a", 64)}/status"},
            {device.device_id, "//status"}
          ] do
        payload = %{
          device_id: dev_id,
          event: %{
            type: "incoming_data",
            interface: "io.edgehog.devicemanager.apps.AvailablePublicKeys",
            path: event_path,
            value: "Present"
          },
          timestamp: DateTime.to_iso8601(DateTime.utc_now())
        }

        conn
        |> put_req_header("astarte-realm", realm.name)
        |> post(path, payload)
        |> response(422)
      end
    end
  end

  describe "AvailableImagePolicies and ImagePolicyEvent triggers" do
    test "AvailableImagePolicies broadcasts status updates and unset on Edgehog.PubSub", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      policy = image_policy_fixture(tenant: tenant)
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      topic = AvailableImagePolicies.topic(device.id, policy.registry_id)
      assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

      payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.AvailableImagePolicies",
          path: "/#{policy.registry_id}/status",
          value: "Present"
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, payload)
      |> response(200)

      assert_receive {:image_policy_status_updated,
                      %{
                        device_id: device_id,
                        registry_id: registry_id,
                        status: :present,
                        tenant_id: tenant_id
                      }}

      assert device_id == device.id
      assert registry_id == policy.registry_id
      assert tenant_id == tenant.tenant_id

      unset_payload = put_in(payload, [:event, :value], nil)

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, unset_payload)
      |> response(200)

      assert_receive {:image_policy_status_updated, %{status: :unset}}
    end

    test "ImagePolicyEvent broadcasts Created, Removed, and Error lifecycle events", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      registry_id = String.duplicate("c", 64)
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      topic = ImagePolicyEvent.topic(device.id, registry_id)
      assert :ok = Phoenix.PubSub.subscribe(Edgehog.PubSub, topic)

      payload = %{
        device_id: device.device_id,
        event: %{
          type: "incoming_data",
          interface: "io.edgehog.devicemanager.apps.ImagePolicyEvent",
          path: "/#{registry_id}",
          value: %{
            "status" => "Created",
            "message" => "Policy applied",
            "addInfo" => []
          }
        },
        timestamp: DateTime.to_iso8601(DateTime.utc_now())
      }

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, payload)
      |> response(200)

      assert_receive {:image_policy_event,
                      %{
                        device_id: device_id,
                        registry_id: ^registry_id,
                        status: :created,
                        message: "Policy applied",
                        add_info: []
                      }}

      assert device_id == device.id

      removed_payload = put_in(payload, [:event, :value], %{"status" => "Removed"})

      conn
      |> put_req_header("astarte-realm", realm.name)
      |> post(path, removed_payload)
      |> response(200)

      assert_receive {:image_policy_event,
                      %{
                        status: :removed,
                        message: "",
                        add_info: []
                      }}
    end

    test "ImagePolicyEvent returns 422 when path, payload, or status is invalid", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)
      registry_id = String.duplicate("8", 64)

      for {event_path, event_value} <- [
            {"/", %{"status" => "Created"}},
            {"/#{registry_id}/extra", %{"status" => "Created"}},
            {"/#{registry_id}", %{"message" => "missing status"}},
            {"/#{registry_id}", %{"status" => "Unknown"}}
          ] do
        payload = %{
          device_id: device.device_id,
          event: %{
            type: "incoming_data",
            interface: "io.edgehog.devicemanager.apps.ImagePolicyEvent",
            path: event_path,
            value: event_value
          },
          timestamp: DateTime.to_iso8601(DateTime.utc_now())
        }

        conn
        |> put_req_header("astarte-realm", realm.name)
        |> post(path, payload)
        |> response(422)
      end
    end

    test "AvailableImagePolicies returns 422 for unknown device or empty registry_id path", %{
      conn: conn,
      realm: realm,
      device: device,
      tenant: tenant
    } do
      path = Routes.astarte_trigger_path(conn, :process_event, tenant.slug)

      for {dev_id, event_path} <- [
            {"unknown-device", "/#{String.duplicate("b", 64)}/status"},
            {device.device_id, "//status"}
          ] do
        payload = %{
          device_id: dev_id,
          event: %{
            type: "incoming_data",
            interface: "io.edgehog.devicemanager.apps.AvailableImagePolicies",
            path: event_path,
            value: "Present"
          },
          timestamp: DateTime.to_iso8601(DateTime.utc_now())
        }

        conn
        |> put_req_header("astarte-realm", realm.name)
        |> post(path, payload)
        |> response(422)
      end
    end
  end
end
