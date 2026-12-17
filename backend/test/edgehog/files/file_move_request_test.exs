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

defmodule Edgehog.Files.FileMoveRequestTest do
  use Edgehog.DataCase, async: true

  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.FileMoveRequest, as: AstarteFileMoveRequest
  alias Edgehog.Error.AstarteAPIError
  alias Edgehog.Files
  alias Edgehog.Files.FileMoveRequest.Provisioner.Audit
  alias Edgehog.Files.FileMoveRequest.Provisioner.Core

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)

    %{tenant: tenant, device: device}
  end

  describe "FileMoveRequest actions" do
    test "create_pending creates a pending move request without sending to Astarte", %{
      tenant: tenant,
      device: device
    } do
      reject(&AstarteFileMoveRequest.request_move/3)

      assert {:ok, fmr} =
               Files.create_pending_file_move_request(
                 %{
                   source_file_id: "src-id",
                   destination_file_id: "dst-id",
                   force: true,
                   device_id: device.id
                 },
                 tenant: tenant
               )

      assert fmr.status == :pending
      assert fmr.source_file_id == "src-id"
      assert fmr.destination_file_id == "dst-id"
      assert fmr.force == true
      assert fmr.device_id == device.id
    end

    test "send_file_move_request sends MoveFile request and updates status to :sent", %{
      tenant: tenant,
      device: device
    } do
      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: "src-1",
          destination_file_id: "dst-1",
          force: true
        )

      expect(AstarteFileMoveRequest, :request_move, fn _client, device_id, request_data ->
        assert device_id == device.device_id
        assert request_data.id == fmr.id
        assert request_data.source == "src-1"
        assert request_data.destination == "dst-1"
        assert request_data.force == true
        :ok
      end)

      assert :ok = Files.send_file_move_request(fmr, tenant: tenant)

      reloaded = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded.status == :sent
    end

    test "send_file_move_request wraps Astarte API errors", %{tenant: tenant, device: device} do
      fmr = file_move_request_fixture(tenant: tenant, device_id: device.id)

      expect(AstarteFileMoveRequest, :request_move, fn _client, _device_id, _request_data ->
        {:error, %Astarte.Client.APIError{status: 503, response: "Unavailable"}}
      end)

      assert {:error, %Ash.Error.Invalid{errors: [%AstarteAPIError{status: 503}]}} =
               Files.send_file_move_request(fmr, tenant: tenant)

      reloaded = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded.status == :pending
    end

    test "set_response on :completed marks temporary source DeviceFile as deleted", %{
      tenant: tenant,
      device: device
    } do
      source_file = device_file_fixture(tenant: tenant, device_id: device.id)

      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: source_file.file_id,
          status: :sent
        )

      assert {:ok, updated} =
               Files.set_file_move_response(
                 fmr,
                 %{status: :completed, response_code: 0, response_messages: []},
                 tenant: tenant
               )

      assert updated.status == :completed
      assert updated.response_code == 0

      reloaded_file = Files.fetch_device_file!(source_file.id, tenant: tenant)
      assert reloaded_file.deleted == true
    end

    test "set_response on :completed is a no-op when source DeviceFile does not exist", %{
      tenant: tenant,
      device: device
    } do
      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: Ash.UUIDv7.generate(),
          status: :sent
        )

      assert {:ok, updated} =
               Files.set_file_move_response(
                 fmr,
                 %{status: :completed, response_code: 0, response_messages: []},
                 tenant: tenant
               )

      assert updated.status == :completed
    end

    test "set_response and mark_as_failed reject already terminal records", %{
      tenant: tenant,
      device: device
    } do
      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :completed,
          response_code: 0,
          response_messages: ["ok"]
        )

      assert {:error, %Ash.Error.Invalid{}} =
               Files.set_file_move_response(
                 fmr,
                 %{status: :failed, response_code: 2, response_messages: ["ENOENT"]},
                 tenant: tenant
               )

      assert {:error, %Ash.Error.Invalid{}} =
               Files.mark_file_move_request_as_failed(
                 fmr,
                 %{response_messages: ["timeout"]},
                 tenant: tenant
               )

      reloaded = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded.status == :completed
      assert reloaded.response_code == 0
      assert reloaded.response_messages == ["ok"]
    end
  end

  describe "Provisioner Core and Audit" do
    test "ready?/1 returns true only for terminal statuses" do
      assert Core.ready?(%{status: :completed})
      assert Core.ready?(%{status: :failed})
      refute Core.ready?(%{status: :pending})
      refute Core.ready?(%{status: :sent})
    end

    test "topics and name follow provisioner conventions" do
      id = Ash.UUIDv7.generate()

      assert Core.topic(%{id: id}) == "ready:file_move_requests:#{id}"
      assert Core.subscribe_topic(%{id: id}) == "file_move_requests:#{id}"

      assert Core.name(%{id: id}) ==
               {:via, Registry, {Edgehog.Files.FileMoveRequest.Provisioner.Registry, id}}
    end

    test "reconcile/2 returns :not_found for pending and {:ok, fmr} for sent", %{
      tenant: tenant,
      device: device
    } do
      pending = file_move_request_fixture(tenant: tenant, device_id: device.id, status: :pending)
      sent = file_move_request_fixture(tenant: tenant, device_id: device.id, status: :sent)

      assert :not_found == Core.reconcile(pending, tenant: tenant)
      assert {:ok, reloaded} = Core.reconcile(sent, tenant: tenant)
      assert reloaded.id == sent.id
    end

    test "Audit.provisioning_failed/5 marks non-terminal request as failed", %{
      tenant: tenant,
      device: device
    } do
      fmr = file_move_request_fixture(tenant: tenant, device_id: device.id, status: :sent)

      Audit.provisioning_failed(fmr, [tenant: tenant], System.monotonic_time(), 3, :timeout_hit)

      reloaded = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded.status == :failed
      assert ["File move provisioning failed: operation timed out"] = reloaded.response_messages
    end
  end
end
