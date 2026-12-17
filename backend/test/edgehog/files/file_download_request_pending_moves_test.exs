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

defmodule Edgehog.Files.FileDownloadRequestPendingMovesTest do
  use Edgehog.DataCase, async: true

  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.FileTransferCapabilities
  alias Edgehog.Files
  alias Edgehog.Files.EphemeralFile
  alias Edgehog.Files.FileDownloadRequest
  alias Edgehog.Files.FileDownloadRequest.Provisioner, as: DownloadProvisioner
  alias Edgehog.Files.FileDownloadRequest.Provisioner.Audit, as: DownloadAudit
  alias Edgehog.Files.FileMoveRequest.Provisioner, as: MoveProvisioner

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)

    stub(EphemeralFile, :delete, fn _tenant_id, _id, _url -> :ok end)

    stub(FileTransferCapabilities, :get, fn _client, _device_id ->
      {:ok,
       %FileTransferCapabilities{
         unix_permissions: false,
         server_to_device: %{storage: [], streaming: nil, filesystem: nil},
         device_to_server: %{storage: nil, streaming: nil, filesystem: nil}
       }}
    end)

    %{tenant: tenant, device: device}
  end

  describe "run_provisioner: false context flag" do
    test "suppresses automatic provisioning on :from_file_bind", %{
      tenant: tenant,
      device: device
    } do
      reject(&DownloadProvisioner.provision/2)

      assert {:ok, fdr} =
               FileDownloadRequest
               |> Ash.Changeset.for_create(
                 :from_file_bind,
                 %{
                   url: "https://example.test/file",
                   file_name: "app.conf",
                   uncompressed_file_size_bytes: 128,
                   digest: unique_file_digest(),
                   encoding: "",
                   destination_type: :storage,
                   device_id: device.id
                 },
                 tenant: tenant,
                 context: %{run_provisioner: false}
               )
               |> Ash.create()

      assert fdr.status == :pending
    end

    test "suppresses automatic provisioning on :managed via shared context", %{
      tenant: tenant,
      device: device
    } do
      reject(&DownloadProvisioner.provision/2)

      file = file_fixture(tenant: tenant)

      assert {:ok, fdr} =
               FileDownloadRequest
               |> Ash.Changeset.for_create(
                 :managed,
                 %{
                   file_id: file.id,
                   device_id: device.id,
                   destination_type: :storage
                 },
                 tenant: tenant,
                 context: %{shared: %{run_provisioner: false}}
               )
               |> Ash.create()

      assert fdr.status == :pending
    end
  end

  describe "pending move dispatch on :set_response" do
    test "starts FileMoveRequest.Provisioner on :completed and ignores duplicate responses", %{
      tenant: tenant,
      device: device
    } do
      fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :sent
        )

      {:ok, fmr} =
        Files.create_pending_file_move_request(
          %{
            device_id: device.id,
            source_file_id: fdr.id,
            destination_file_id: "dst-1",
            source_file_download_request_id: fdr.id,
            force: true
          },
          tenant: tenant
        )

      expect(MoveProvisioner, :provision, 1, fn move_req, prov_tenant ->
        assert move_req.id == fmr.id
        assert prov_tenant.tenant_id == tenant.tenant_id
        # Simulate move provisioner transitioning move request to :sent
        {:ok, _} = Files.set_file_move_status(move_req, %{status: :sent}, tenant: prov_tenant)
        {:ok, self()}
      end)

      assert {:ok, completed_fdr} =
               Files.set_file_download_response(
                 fdr,
                 [status: :completed, progress_percentage: 100, response_code: 0],
                 tenant: tenant
               )

      assert Ash.load!(completed_fdr, :pending_move_requests, tenant: tenant).pending_move_requests ==
               []

      # Duplicate response does not re-dispatch move provisioner
      assert {:ok, _} =
               Files.set_file_download_response(
                 completed_fdr,
                 [status: :completed, progress_percentage: 100, response_code: 0],
                 tenant: tenant
               )
    end

    test "marks pending FileMoveRequest as failed on :failed", %{
      tenant: tenant,
      device: device
    } do
      reject(&MoveProvisioner.provision/2)

      fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :sent
        )

      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: fdr.id,
          source_file_download_request_id: fdr.id,
          status: :pending
        )

      assert {:ok, failed_fdr} =
               Files.set_file_download_response(
                 fdr,
                 [
                   status: :failed,
                   progress_percentage: 0,
                   response_code: 28,
                   response_message: "No space left on device"
                 ],
                 tenant: tenant
               )

      assert Ash.load!(failed_fdr, :pending_move_requests, tenant: tenant).pending_move_requests ==
               []

      reloaded_fmr = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded_fmr.status == :failed

      assert reloaded_fmr.response_messages == [
               "File download failed (code 28): No space left on device"
             ]
    end

    test "marks FileMoveRequest as failed if MoveProvisioner.provision returns error", %{
      tenant: tenant,
      device: device
    } do
      fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :sent
        )

      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: fdr.id,
          source_file_download_request_id: fdr.id,
          status: :pending
        )

      expect(MoveProvisioner, :provision, fn _move_req, _tenant ->
        {:error, :supervisor_unavailable}
      end)

      assert {:ok, _} =
               Files.set_file_download_response(
                 fdr,
                 [status: :completed, progress_percentage: 100, response_code: 0],
                 tenant: tenant
               )

      reloaded_fmr = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded_fmr.status == :failed
    end
  end

  describe "Provisioner give-up failure handling" do
    test "DownloadAudit.provisioning_failed/5 fails pending moves when non-terminal", %{
      tenant: tenant,
      device: device
    } do
      fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :sent
        )

      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: fdr.id,
          source_file_download_request_id: fdr.id,
          status: :pending
        )

      DownloadAudit.provisioning_failed(
        fdr,
        [tenant: tenant],
        System.monotonic_time(),
        2,
        :device_offline
      )

      assert Ash.load!(fdr, :pending_move_requests, tenant: tenant).pending_move_requests == []

      reloaded_fmr = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded_fmr.status == :failed

      assert reloaded_fmr.response_messages == [
               "File download provisioning failed: device is offline"
             ]
    end

    test "fail_file_download_pending_moves rejects terminal downloads", %{
      tenant: tenant,
      device: device
    } do
      fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          status: :completed
        )

      fmr =
        file_move_request_fixture(
          tenant: tenant,
          device_id: device.id,
          source_file_id: fdr.id,
          source_file_download_request_id: fdr.id,
          status: :pending
        )

      assert {:error, %Ash.Error.Invalid{}} =
               Files.fail_file_download_pending_moves(
                 fdr,
                 %{response_messages: ["timeout"]},
                 tenant: tenant
               )

      reloaded_fmr = Files.fetch_file_move_request!(fmr.id, tenant: tenant)
      assert reloaded_fmr.status == :pending
    end
  end
end
