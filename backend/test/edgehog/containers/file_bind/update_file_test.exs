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

defmodule Edgehog.Containers.FileBind.UpdateFileTest do
  use Edgehog.DataCase, async: false

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures
  import Edgehog.TenantsFixtures
  import ExUnit.CaptureLog

  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.FileTransferCapabilities
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Audit.Event, as: AuditEvent
  alias Edgehog.Config
  alias Edgehog.Containers
  alias Edgehog.Containers.FileBind
  alias Edgehog.Containers.FileBind.Update
  alias Edgehog.Files
  alias Edgehog.Files.EphemeralFile
  alias Edgehog.Files.FileDownloadRequest.Provisioner, as: DownloadProvisioner
  alias Edgehog.Files.FileDownloadRequest.Provisioner.Audit, as: DownloadAudit
  alias Edgehog.Files.FileMoveRequest.Provisioner, as: MoveProvisioner
  alias Edgehog.Files.FileMoveRequest.Provisioner.Audit, as: MoveAudit
  alias Edgehog.Storage
  alias Edgehog.Triggers.IncomingData.Handlers.StorageResponse

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)

    stub_device_supports_move()

    stub(FileTransferCapabilities, :get, fn _client, _device_id ->
      {:ok,
       %FileTransferCapabilities{
         unix_permissions: true,
         server_to_device: %{storage: [], streaming: nil, filesystem: nil},
         device_to_server: %{storage: nil, streaming: nil, filesystem: nil}
       }}
    end)

    stub(EphemeralFile, :delete, fn _tenant_id, _id, _url -> :ok end)
    stub(DownloadProvisioner, :provision, fn _fdr, _tenant -> {:ok, self()} end)
    stub(MoveProvisioner, :provision, fn _fmr, _tenant -> {:ok, self()} end)

    stub(Storage, :read_presigned_url, fn path ->
      {:ok, %{get_url: "https://storage.test/get/#{path}"}}
    end)

    stub(Storage, :create_presigned_urls, fn path ->
      {:ok,
       %{
         put_url: "https://storage.test/put/#{path}",
         get_url: "https://storage.test/get/#{path}"
       }}
    end)

    stub(Storage, :delete, fn _path -> :ok end)

    %{tenant: tenant, device: device}
  end

  defp stub_device_supports_move do
    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok,
       %DeviceStatus{
         introspection: %{
           "io.edgehog.devicemanager.storage.MoveFile" => %InterfaceVersion{major: 0, minor: 1},
           "io.edgehog.devicemanager.storage.Response" => %InterfaceVersion{major: 0, minor: 2}
         }
       }}
    end)
  end

  defp stub_device_without_move do
    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok,
       %DeviceStatus{
         introspection: %{
           "io.edgehog.devicemanager.storage.Response" => %InterfaceVersion{major: 0, minor: 1}
         }
       }}
    end)
  end

  defp deployed_file_bind(tenant, device, attrs \\ %{}) do
    container = container_fixture(tenant: tenant)

    file_mount =
      file_mount_fixture(
        tenant: tenant,
        container_id: container.id,
        mountpoint: "/etc/service/app.conf"
      )

    deployment = deployment_fixture(tenant: tenant, device_id: device.id)

    container_deployment =
      container_deployment_fixture(
        tenant: tenant,
        device_id: device.id,
        container_id: container.id
      )

    Edgehog.Containers.DeploymentContainerDeployment
    |> Ash.Changeset.for_create(
      :create,
      %{deployment_id: deployment.id, container_deployment_id: container_deployment.id},
      tenant: tenant
    )
    |> Ash.create!()

    initial_fdr =
      manual_file_download_request_fixture(
        tenant: tenant,
        device_id: device.id,
        status: :completed
      )

    base_attrs = %{
      container_deployment_id: container_deployment.id,
      device_id: device.id,
      file_mount_id: file_mount.id,
      file_download_request_id: initial_fdr.id,
      file_name: "v1.conf",
      uncompressed_file_size_bytes: 100,
      digest: unique_file_digest(),
      encoding: "",
      uploaded: true,
      storage_key: nil,
      file_mode: 0o644,
      user_id: 1000,
      group_id: 1000,
      state: :available
    }

    file_bind =
      FileBind
      |> Ash.Changeset.for_create(:create_fixture, Map.merge(base_attrs, attrs), tenant: tenant)
      |> Ash.create!()

    %{file_bind: file_bind, deployment: deployment, initial_fdr: initial_fdr}
  end

  describe "full presigned upload lifecycle" do
    test "downloads, moves with force: true, swaps metadata, deletes old object & source DeviceFile, preserves state and registers audit events",
         %{tenant: tenant, device: device} do
      stub(Config, :audit_store_events?, fn -> true end)

      %{file_bind: file_bind, initial_fdr: initial_fdr} =
        deployed_file_bind(tenant, device)

      # Step 1: Load replacement_upload presigned PUT URL & versioned storage key
      assert %{replacement_upload: %{upload_url: upload_url, storage_key: storage_key}} =
               Containers.fetch_file_bind!(file_bind.id,
                 tenant: tenant,
                 load: :replacement_upload
               )

      assert upload_url =~
               "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{storage_key}"

      new_digest = unique_file_digest()

      # Step 2: Initiate update_file (FileBind stays untouched while downloading)
      assert {:ok, updated_bind} =
               Containers.update_file_bind(
                 file_bind,
                 %{
                   storage_key: storage_key,
                   file_name: "v2.conf",
                   uncompressed_file_size_bytes: 256,
                   digest: new_digest,
                   encoding: "",
                   file_mode: 0o600
                 },
                 tenant: tenant
               )

      assert updated_bind.file_name == "v1.conf"
      assert updated_bind.file_mode == 0o644
      assert updated_bind.state == :available
      assert updated_bind.target_file_id == initial_fdr.id

      loaded =
        Ash.load!(
          updated_bind,
          [latest_update: [:file_name, :file_download_request, :file_move_request]],
          tenant: tenant
        )

      update = loaded.latest_update
      assert update.status == :downloading
      assert update.file_name == "v2.conf"

      fdr = update.file_download_request
      fmr = update.file_move_request
      assert fdr.file_mode == 0o600
      assert fdr.user_id == 1000
      assert fdr.group_id == 1000
      assert fmr.source_file_id == fdr.id
      assert fmr.destination_file_id == initial_fdr.id
      assert fmr.force == true

      # Simulate device publishing temporary source DeviceFile for new download
      temp_device_file =
        device_file_fixture(tenant: tenant, device_id: device.id, file_id: fdr.id)

      # Step 3: Download completes -> FileBind.Update transitions to :moving, MoveProvisioner starts
      expect(MoveProvisioner, :provision, fn move_req, _prov_tenant ->
        assert move_req.id == fmr.id
        {:ok, self()}
      end)

      assert {:ok, _} =
               Files.set_file_download_response(
                 fdr,
                 [status: :completed, progress_percentage: 100, response_code: 0],
                 tenant: tenant
               )

      assert Ash.get!(Update, update.id, tenant: tenant).status == :moving

      # Step 4: Move completes -> old legacy object deleted, FileBind updated, source DeviceFile deleted
      old_legacy_path = "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/file"

      expect(Storage, :delete, fn path ->
        assert path == old_legacy_path
        :ok
      end)

      assert {:ok, _} =
               StorageResponse.handle_event(
                 %{value: %{"type" => "move", "id" => fmr.id, "code" => 0, "messages" => []}},
                 [],
                 %{tenant: tenant}
               )

      final_bind = Containers.fetch_file_bind!(file_bind.id, tenant: tenant, load: :latest_update)
      assert final_bind.state == :available
      assert final_bind.target_file_id == initial_fdr.id
      assert final_bind.file_download_request_id == fdr.id
      assert final_bind.file_name == "v2.conf"
      assert final_bind.uncompressed_file_size_bytes == 256
      assert final_bind.digest == new_digest
      assert final_bind.uploaded == true
      assert final_bind.storage_key == storage_key
      assert final_bind.file_mode == 0o600
      assert final_bind.user_id == 1000
      assert final_bind.group_id == 1000
      assert final_bind.latest_update.status == :completed

      assert Files.fetch_device_file!(temp_device_file.id, tenant: tenant).deleted == true

      audit_events = Ash.read!(AuditEvent, tenant: tenant)
      messages = Enum.map(audit_events, & &1.message)
      assert "Running #{FileBind}.update_file" in messages
      assert "Running #{Update}.complete" in messages
    end

    test "consecutive edits (v1 -> v2 -> v3) preserve immutable target_file_id and delete v2 bucket key",
         %{tenant: tenant, device: device} do
      %{file_bind: file_bind, initial_fdr: initial_fdr} = deployed_file_bind(tenant, device)

      # v1 -> v2
      v2_key = Ash.UUIDv7.generate()

      {:ok, bind_v1} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: v2_key,
            file_name: "v2.conf",
            uncompressed_file_size_bytes: 50,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{file_download_request: fdr_v2, file_move_request: fmr_v2}} =
        Ash.load!(bind_v1, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_download_response(
          fdr_v2,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr_v2,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      bind_v2 = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert bind_v2.storage_key == v2_key
      assert bind_v2.file_download_request_id == fdr_v2.id
      assert bind_v2.target_file_id == initial_fdr.id

      # v2 -> v3
      v3_key = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          bind_v2,
          %{
            storage_key: v3_key,
            file_name: "v3.conf",
            uncompressed_file_size_bytes: 75,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{file_download_request: fdr_v3, file_move_request: fmr_v3}} =
        Ash.load!(bind_v2, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      # Destination is STILL the original v1 target_file_id!
      assert fmr_v3.destination_file_id == initial_fdr.id
      assert fmr_v3.source_file_id == fdr_v3.id

      expected_v2_path =
        "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{v2_key}"

      expect(Storage, :delete, fn path ->
        assert path == expected_v2_path
        :ok
      end)

      {:ok, _} =
        Files.set_file_download_response(
          fdr_v3,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr_v3,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      bind_v3 = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert bind_v3.target_file_id == initial_fdr.id
      assert bind_v3.storage_key == v3_key
      assert bind_v3.file_name == "v3.conf"
    end
  end

  describe "repository file replacement" do
    test "replaces with a repository file and never deletes shared repository object on later edits",
         %{tenant: tenant, device: device} do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device, %{uploaded: false})
      repo_file_1 = file_fixture(tenant: tenant, name: "repo-v1.conf")
      repo_file_2 = file_fixture(tenant: tenant, name: "repo-v2.conf")

      reject(&Storage.delete/1)

      {:ok, bind} =
        Containers.update_file_bind(file_bind, %{file_id: repo_file_1.id}, tenant: tenant)

      %{latest_update: %{file_download_request: fdr1, file_move_request: fmr1}} =
        Ash.load!(bind, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_download_response(
          fdr1,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr1,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      bind_after_repo1 = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert bind_after_repo1.uploaded == false
      assert bind_after_repo1.storage_key == nil
      assert bind_after_repo1.file_name == "repo-v1.conf"

      # Subsequent replacement with another repository file must ALSO never call Storage.delete/1
      {:ok, _} =
        Containers.update_file_bind(bind_after_repo1, %{file_id: repo_file_2.id}, tenant: tenant)

      %{latest_update: %{file_download_request: fdr2, file_move_request: fmr2}} =
        Ash.load!(bind_after_repo1, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_download_response(
          fdr2,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr2,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      bind_after_repo2 = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert bind_after_repo2.file_name == "repo-v2.conf"
      assert bind_after_repo2.uploaded == false
    end

    test "replaces a DeviceFile-backed FileBind, backfilling target_file_id to device_file.file_id and clearing device_file_id on completion",
         %{tenant: tenant, device: device} do
      device_file = device_file_fixture(tenant: tenant, device_id: device.id)

      %{file_bind: file_bind} =
        deployed_file_bind(tenant, device, %{
          file_download_request_id: nil,
          device_file_id: device_file.id,
          uploaded: false,
          storage_key: nil
        })

      new_key = Ash.UUIDv7.generate()

      {:ok, initiated_bind} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: new_key,
            file_name: "from-upload.conf",
            uncompressed_file_size_bytes: 42,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      assert initiated_bind.target_file_id == device_file.file_id
      assert initiated_bind.device_file_id == device_file.id

      %{latest_update: %{file_download_request: fdr, file_move_request: fmr}} =
        Ash.load!(initiated_bind, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      assert fmr.destination_file_id == device_file.file_id
      assert fmr.source_file_id == fdr.id
      assert fmr.force == true

      reject(&Storage.delete/1)

      {:ok, _} =
        Files.set_file_download_response(
          fdr,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      final_bind = Containers.fetch_file_bind!(file_bind.id, tenant: tenant, load: :latest_update)
      assert final_bind.target_file_id == device_file.file_id
      assert final_bind.device_file_id == nil
      assert final_bind.file_download_request_id == fdr.id
      assert final_bind.uploaded == true
      assert final_bind.storage_key == new_key
      assert final_bind.file_name == "from-upload.conf"
      assert final_bind.latest_update.status == :completed
    end

    test "preserves nil permissions when FileBind and update omit POSIX overrides", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: file_bind} =
        deployed_file_bind(tenant, device, %{
          file_mode: nil,
          user_id: nil,
          group_id: nil
        })

      new_key = Ash.UUIDv7.generate()

      {:ok, initiated_bind} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: new_key,
            file_name: "default-perms.conf",
            uncompressed_file_size_bytes: 32,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{file_download_request: fdr, file_move_request: fmr}} =
        Ash.load!(initiated_bind, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      assert is_nil(fdr.file_mode)
      assert is_nil(fdr.user_id)
      assert is_nil(fdr.group_id)

      {:ok, _} =
        Files.set_file_download_response(
          fdr,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_move_response(
          fmr,
          [status: :completed, response_code: 0, response_messages: []],
          tenant: tenant
        )

      final_bind = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert is_nil(final_bind.file_mode)
      assert is_nil(final_bind.user_id)
      assert is_nil(final_bind.group_id)
    end
  end

  describe "failure isolation and new-object cleanup" do
    test "download failure cleans up NEW upload and leaves FileBind untouched", %{
      tenant: tenant,
      device: device
    } do
      stub(Config, :audit_store_events?, fn -> true end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)
      new_key = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: new_key,
            file_name: "broken.conf",
            uncompressed_file_size_bytes: 12,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{id: update_id, file_download_request: fdr}} =
        Ash.load!(file_bind, [latest_update: [:file_download_request]], tenant: tenant)

      expected_new_path =
        "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{new_key}"

      expect(Storage, :delete, fn path ->
        assert path == expected_new_path
        :ok
      end)

      {:ok, _} =
        Files.set_file_download_response(
          fdr,
          [
            status: :failed,
            progress_percentage: 0,
            response_code: 5,
            response_message: "I/O error"
          ],
          tenant: tenant
        )

      failed_update = Ash.get!(Update, update_id, tenant: tenant)
      assert failed_update.status == :failed
      assert failed_update.error_message =~ "I/O error"

      reloaded_bind = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert reloaded_bind.file_name == "v1.conf"
      assert reloaded_bind.state == :available
      assert reloaded_bind.storage_key == nil

      audit_events = Ash.read!(AuditEvent, tenant: tenant)
      messages = Enum.map(audit_events, & &1.message)
      assert "Running #{Update}.fail" in messages
    end

    test "move failure cleans up NEW upload and leaves FileBind untouched", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device)
      new_key = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: new_key,
            file_name: "bad-move.conf",
            uncompressed_file_size_bytes: 12,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{id: update_id, file_download_request: fdr, file_move_request: fmr}} =
        Ash.load!(file_bind, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_download_response(
          fdr,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      expected_new_path =
        "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{new_key}"

      expect(Storage, :delete, fn path ->
        assert path == expected_new_path
        :ok
      end)

      {:ok, _} =
        StorageResponse.handle_event(
          %{value: %{"type" => "move", "id" => fmr.id, "code" => 13, "messages" => ["EACCES"]}},
          [],
          %{tenant: tenant}
        )

      failed_update = Ash.get!(Update, update_id, tenant: tenant)
      assert failed_update.status == :failed
      assert failed_update.error_message =~ "EACCES"

      reloaded_bind = Containers.fetch_file_bind!(file_bind.id, tenant: tenant)
      assert reloaded_bind.file_name == "v1.conf"
      assert reloaded_bind.state == :available
    end

    test "provisioner give-up (download or move) unlocks FileBind.Update and deletes NEW upload",
         %{tenant: tenant, device: device} do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device)
      key_1 = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: key_1,
            file_name: "timeout-dl.conf",
            uncompressed_file_size_bytes: 10,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{id: u1_id, file_download_request: fdr1}} =
        Ash.load!(file_bind, [latest_update: [:file_download_request]], tenant: tenant)

      expect(Storage, :delete, fn path ->
        assert path == "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{key_1}"
        :ok
      end)

      DownloadAudit.provisioning_failed(
        fdr1,
        [tenant: tenant],
        System.monotonic_time(),
        1,
        :timeout_hit
      )

      assert Ash.get!(Update, u1_id, tenant: tenant).status == :failed

      # Now the FileBind is unlocked and accepts a new update, whose move provisioner gives up
      key_2 = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: key_2,
            file_name: "timeout-move.conf",
            uncompressed_file_size_bytes: 10,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      %{latest_update: %{id: u2_id, file_download_request: fdr2, file_move_request: fmr2}} =
        Ash.load!(file_bind, [latest_update: [:file_download_request, :file_move_request]],
          tenant: tenant
        )

      {:ok, _} =
        Files.set_file_download_response(
          fdr2,
          [status: :completed, progress_percentage: 100, response_code: 0],
          tenant: tenant
        )

      expect(Storage, :delete, fn path ->
        assert path == "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{key_2}"
        :ok
      end)

      MoveAudit.provisioning_failed(
        fmr2,
        [tenant: tenant],
        System.monotonic_time(),
        1,
        :device_offline
      )

      u2 = Ash.get!(Update, u2_id, tenant: tenant)
      assert u2.status == :failed
      assert u2.error_message =~ "device is offline"
    end

    test "destroying a FileBind with an in-flight upload cleans up both active and update objects",
         %{tenant: tenant, device: device} do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device)
      new_key = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: new_key,
            file_name: "in-flight.conf",
            uncompressed_file_size_bytes: 10,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      test_pid = self()

      stub(Storage, :delete, fn path ->
        send(test_pid, {:deleted, path})
        :ok
      end)

      assert :ok = Containers.destroy_file_bind(file_bind, tenant: tenant)

      expected_old = "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/file"
      expected_new = "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{new_key}"

      assert_received {:deleted, ^expected_old}
      assert_received {:deleted, ^expected_new}
    end

    test "list_file_binds_with_objects! and tenant cleanup delete active bind and update objects" do
      cleanup_tenant = tenant_fixture()
      cleanup_device = device_fixture(tenant: cleanup_tenant)

      %{file_bind: uploaded_bind} = deployed_file_bind(cleanup_tenant, cleanup_device)

      %{file_bind: repo_bind} =
        deployed_file_bind(cleanup_tenant, cleanup_device, %{
          uploaded: false,
          storage_key: nil
        })

      in_flight_key = Ash.UUIDv7.generate()

      {:ok, _} =
        Containers.update_file_bind(
          repo_bind,
          %{
            storage_key: in_flight_key,
            file_name: "pending.conf",
            uncompressed_file_size_bytes: 12,
            digest: unique_file_digest()
          },
          tenant: cleanup_tenant
        )

      assert [_, _] =
               binds = Containers.list_file_binds_with_objects!(tenant: cleanup_tenant)

      by_id = Map.new(binds, &{&1.id, &1})
      assert by_id[uploaded_bind.id].active_update_storage_keys == []
      assert by_id[repo_bind.id].active_update_storage_keys == [in_flight_key]

      test_pid = self()

      stub(Storage, :delete, fn path ->
        send(test_pid, {:deleted, path})
        :ok
      end)

      assert :ok = Edgehog.Tenants.destroy_tenant!(cleanup_tenant)

      expected_uploaded =
        "uploads/tenants/#{cleanup_tenant.tenant_id}/file_binds/#{uploaded_bind.id}/file"

      expected_in_flight =
        "uploads/tenants/#{cleanup_tenant.tenant_id}/file_binds/#{repo_bind.id}/#{in_flight_key}"

      assert_received {:deleted, ^expected_uploaded}
      assert_received {:deleted, ^expected_in_flight}
    end

    test "provisioner start failure in after_transaction unlocks FileBind.Update and deletes NEW upload",
         %{tenant: tenant, device: device} do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device)
      new_key = Ash.UUIDv7.generate()
      expected_new = "uploads/tenants/#{tenant.tenant_id}/file_binds/#{file_bind.id}/#{new_key}"

      expect(DownloadProvisioner, :provision, fn _fdr, _tenant ->
        {:error, :supervisor_unavailable}
      end)

      expect(Storage, :delete, fn path ->
        assert path == expected_new
        :ok
      end)

      assert {:error, _} =
               Containers.update_file_bind(
                 file_bind,
                 %{
                   storage_key: new_key,
                   file_name: "start-fail.conf",
                   uncompressed_file_size_bytes: 10,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      loaded = Ash.load!(file_bind, :latest_update, tenant: tenant)
      assert loaded.latest_update.status == :failed
      assert loaded.latest_update.error_message =~ "supervisor_unavailable"
    end
  end

  describe "validations and DB integrity" do
    test "rejects concurrent updates via validation and DB partial unique index", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      {:ok, _} =
        Containers.update_file_bind(
          file_bind,
          %{
            storage_key: Ash.UUIDv7.generate(),
            file_name: "first.conf",
            uncompressed_file_size_bytes: 10,
            digest: unique_file_digest()
          },
          tenant: tenant
        )

      assert {:error, error} =
               Containers.update_file_bind(
                 file_bind,
                 %{
                   storage_key: Ash.UUIDv7.generate(),
                   file_name: "second.conf",
                   uncompressed_file_size_bytes: 10,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      assert Exception.message(error) =~ "already in progress"

      # Verify DB partial unique index directly too
      assert {:error, _} =
               Update
               |> Ash.Changeset.for_create(
                 :create,
                 %{file_bind_id: file_bind.id, status: :moving},
                 tenant: tenant
               )
               |> Ash.create()
    end

    test "rejects unprovisioned binds, missing capability, and invalid update sources", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: unprovisioned} = deployed_file_bind(tenant, device, %{state: :created})
      repo_file = file_fixture(tenant: tenant)

      assert {:error, _} =
               Containers.update_file_bind(unprovisioned, %{file_id: repo_file.id},
                 tenant: tenant
               )

      %{file_bind: active_bind} = deployed_file_bind(tenant, device)

      # Missing source
      assert {:error, _} = Containers.update_file_bind(active_bind, %{}, tenant: tenant)

      # Both sources
      assert {:error, _} =
               Containers.update_file_bind(
                 active_bind,
                 %{
                   file_id: repo_file.id,
                   storage_key: Ash.UUIDv7.generate(),
                   file_name: "a.conf",
                   uncompressed_file_size_bytes: 1,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      # Invalid storage_key (path traversal / non-UUID)
      assert {:error, _} =
               Containers.update_file_bind(
                 active_bind,
                 %{
                   storage_key: "../other",
                   file_name: "a.conf",
                   uncompressed_file_size_bytes: 1,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      # Non-v7 UUID (e.g. UUIDv4) is rejected by strict?: true
      assert {:error, _} =
               Containers.update_file_bind(
                 active_bind,
                 %{
                   storage_key: Ash.UUID.generate(),
                   file_name: "a.conf",
                   uncompressed_file_size_bytes: 1,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      # Reusing the currently active storage_key is rejected (including uppercase hex)
      current_key = Ash.UUIDv7.generate()

      %{file_bind: versioned_bind} =
        deployed_file_bind(tenant, device, %{storage_key: current_key})

      assert {:error, error} =
               Containers.update_file_bind(
                 versioned_bind,
                 %{
                   storage_key: current_key,
                   file_name: "same.conf",
                   uncompressed_file_size_bytes: 1,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      assert Exception.message(error) =~ "distinct"

      assert {:error, error} =
               Containers.update_file_bind(
                 versioned_bind,
                 %{
                   storage_key: String.upcase(current_key),
                   file_name: "same.conf",
                   uncompressed_file_size_bytes: 1,
                   digest: unique_file_digest()
                 },
                 tenant: tenant
               )

      assert Exception.message(error) =~ "distinct"

      # Missing device capability
      stub_device_without_move()

      assert {:error, error} =
               Containers.update_file_bind(active_bind, %{file_id: repo_file.id}, tenant: tenant)

      assert Exception.message(error) =~ "file_transfer_move"
    end

    test "emits zero Ash transaction-hook warnings across complete and fail lifecycles", %{
      tenant: tenant,
      device: device
    } do
      prev = Application.get_env(:ash, :warn_on_transaction_hooks?)
      Application.put_env(:ash, :warn_on_transaction_hooks?, true)

      on_exit(fn ->
        if is_nil(prev) do
          Application.delete_env(:ash, :warn_on_transaction_hooks?)
        else
          Application.put_env(:ash, :warn_on_transaction_hooks?, prev)
        end
      end)

      %{file_bind: complete_bind} = deployed_file_bind(tenant, device)
      %{file_bind: fail_bind} = deployed_file_bind(tenant, device)

      log =
        capture_log(fn ->
          {:ok, bind1} =
            Containers.update_file_bind(
              complete_bind,
              %{
                storage_key: Ash.UUIDv7.generate(),
                file_name: "ok.conf",
                uncompressed_file_size_bytes: 10,
                digest: unique_file_digest()
              },
              tenant: tenant
            )

          %{latest_update: %{file_download_request: fdr1, file_move_request: fmr1}} =
            Ash.load!(bind1, [latest_update: [:file_download_request, :file_move_request]],
              tenant: tenant
            )

          {:ok, _} =
            Files.set_file_download_response(
              fdr1,
              [status: :completed, progress_percentage: 100, response_code: 0],
              tenant: tenant
            )

          {:ok, _} =
            Files.set_file_move_response(
              fmr1,
              [status: :completed, response_code: 0, response_messages: []],
              tenant: tenant
            )

          {:ok, bind2} =
            Containers.update_file_bind(
              fail_bind,
              %{
                storage_key: Ash.UUIDv7.generate(),
                file_name: "fail.conf",
                uncompressed_file_size_bytes: 10,
                digest: unique_file_digest()
              },
              tenant: tenant
            )

          %{latest_update: %{file_download_request: fdr2}} =
            Ash.load!(bind2, [latest_update: [:file_download_request]], tenant: tenant)

          {:ok, _} =
            Files.set_file_download_response(
              fdr2,
              [
                status: :failed,
                progress_percentage: 0,
                response_code: 5,
                response_message: "disk error"
              ],
              tenant: tenant
            )
        end)

      refute log =~ "after_transaction"
      refute log =~ "warn_on_transaction_hooks"
    end
  end
end
