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

defmodule Edgehog.Astarte.Device.FileMoveRequestTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures
  import Tesla.Mock

  alias Astarte.Client.AppEngine
  alias Edgehog.Astarte.Device.FileMoveRequest
  alias Edgehog.Astarte.Device.FileMoveRequest.RequestData

  describe "request_move/3" do
    setup do
      tenant = tenant_fixture()
      cluster = cluster_fixture()
      realm = realm_fixture(cluster_id: cluster.id, tenant: tenant)
      device = device_fixture(realm_id: realm.id, tenant: tenant)

      {:ok, appengine_client} =
        AppEngine.new(cluster.base_api_url, realm.name, private_key: realm.private_key)

      {:ok, device: device, appengine_client: appengine_client}
    end

    test "sends MoveFile datastream request with expected payload", %{
      device: device,
      appengine_client: appengine_client
    } do
      request_data = %RequestData{
        id: "move-req-1",
        source: "source-file-id",
        destination: "dest-file-id",
        force: true
      }

      mock(fn %{method: :post, url: url, body: body} ->
        assert url =~
                 "/devices/#{device.device_id}/interfaces/io.edgehog.devicemanager.storage.MoveFile/request"

        assert %{
                 "data" => %{
                   "id" => "move-req-1",
                   "source" => "source-file-id",
                   "destination" => "dest-file-id",
                   "force" => true
                 }
               } = Jason.decode!(body)

        %Tesla.Env{status: 200, body: ""}
      end)

      assert :ok = FileMoveRequest.request_move(appengine_client, device.device_id, request_data)
    end

    test "returns error on Astarte API error", %{
      device: device,
      appengine_client: appengine_client
    } do
      request_data = %RequestData{
        id: "move-req-2",
        source: "source-file-id",
        destination: "dest-file-id",
        force: false
      }

      mock(fn %{method: :post} ->
        %Tesla.Env{status: 500, body: Jason.encode!(%{"errors" => %{"detail" => "Server error"}})}
      end)

      assert {:error, _reason} =
               FileMoveRequest.request_move(appengine_client, device.device_id, request_data)
    end
  end
end
