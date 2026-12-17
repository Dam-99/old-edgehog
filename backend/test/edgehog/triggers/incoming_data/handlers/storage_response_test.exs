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

defmodule Edgehog.Triggers.IncomingData.Handlers.StorageResponseTest do
  use Edgehog.DataCase, async: true

  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Files
  alias Edgehog.Triggers.IncomingData.Handlers.StorageResponse

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)

    %{tenant: tenant, device: device}
  end

  describe "delete responses" do
    test "marks device file deleted and completes delete request on code 0", %{
      tenant: tenant,
      device: device
    } do
      device_file = device_file_fixture(tenant: tenant, device_id: device.id)

      delete_request =
        file_delete_request_fixture(
          tenant: tenant,
          device_id: device.id,
          device_file_id: device_file.id,
          status: :sent
        )

      event = %{
        value: %{
          "type" => "delete",
          "id" => delete_request.id,
          "code" => 0,
          "messages" => []
        }
      }

      assert {:ok, updated} = StorageResponse.handle_event(event, [], %{tenant: tenant})
      assert updated.status == :completed
      assert updated.response_code == 0

      assert Files.fetch_device_file!(device_file.id, tenant: tenant).deleted == true
    end

    test "fails delete request and leaves device file intact on non-zero code", %{
      tenant: tenant,
      device: device
    } do
      device_file = device_file_fixture(tenant: tenant, device_id: device.id)

      delete_request =
        file_delete_request_fixture(
          tenant: tenant,
          device_id: device.id,
          device_file_id: device_file.id,
          status: :sent
        )

      event = %{
        value: %{
          "type" => "delete",
          "id" => delete_request.id,
          "code" => 13,
          "messages" => ["Permission denied"]
        }
      }

      assert {:ok, updated} = StorageResponse.handle_event(event, [], %{tenant: tenant})
      assert updated.status == :failed
      assert updated.response_code == 13
      assert updated.response_messages == ["Permission denied"]

      assert Files.fetch_device_file!(device_file.id, tenant: tenant).deleted == false
    end
  end

  describe "move responses" do
    test "completes move request and marks source DeviceFile deleted on code 0", %{
      tenant: tenant,
      device: device
    } do
      source_file = device_file_fixture(tenant: tenant, device_id: device.id)

      move_request =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: source_file.file_id,
          status: :sent
        )

      event = %{
        value: %{
          "type" => "move",
          "id" => move_request.id,
          "code" => 0,
          "messages" => []
        }
      }

      assert {:ok, updated} = StorageResponse.handle_event(event, [], %{tenant: tenant})
      assert updated.status == :completed
      assert updated.response_code == 0

      assert Files.fetch_device_file!(source_file.id, tenant: tenant).deleted == true
    end

    test "fails move request on non-zero code", %{tenant: tenant, device: device} do
      source_file = device_file_fixture(tenant: tenant, device_id: device.id)

      move_request =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: source_file.file_id,
          status: :sent
        )

      event = %{
        value: %{
          "type" => "move",
          "id" => move_request.id,
          "code" => 2,
          "messages" => ["No such file or directory"]
        }
      }

      assert {:ok, updated} = StorageResponse.handle_event(event, [], %{tenant: tenant})
      assert updated.status == :failed
      assert updated.response_code == 2
      assert updated.response_messages == ["No such file or directory"]

      assert Files.fetch_device_file!(source_file.id, tenant: tenant).deleted == false
    end

    test "ignores duplicate move response when move request is already terminal", %{
      tenant: tenant,
      device: device
    } do
      move_request =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :completed,
          response_code: 0,
          response_messages: ["ok"]
        )

      event = %{
        value: %{
          "type" => "move",
          "id" => move_request.id,
          "code" => 2,
          "messages" => ["No such file"]
        }
      }

      assert {:ok, unchanged} = StorageResponse.handle_event(event, [], %{tenant: tenant})
      assert unchanged.status == :completed
      assert unchanged.response_code == 0
      assert unchanged.response_messages == ["ok"]
    end
  end

  describe "unrecognized response types" do
    test "ignores unknown type gracefully", %{tenant: tenant} do
      event = %{value: %{"type" => "unknown", "id" => "abc", "code" => 0, "messages" => []}}
      assert :ok = StorageResponse.handle_event(event, [], %{tenant: tenant})
    end
  end
end
