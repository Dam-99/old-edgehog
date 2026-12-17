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

defmodule Edgehog.Containers.FileBind.DownloadFileTest do
  use Edgehog.DataCase, async: false

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures
  import Edgehog.TenantsFixtures
  import ExUnit.CaptureLog

  alias Astarte.Client.APIError
  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.FileTransferCapabilities
  alias Edgehog.Astarte.Device.FileUploadRequest, as: AstarteFileUploadRequest
  alias Edgehog.Astarte.Device.FileUploadRequest.RequestData
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Audit.Event, as: AuditEvent
  alias Edgehog.Config
  alias Edgehog.Containers.FileBind
  alias Edgehog.Files
  alias Edgehog.Files.FileUploadRequest
  alias Edgehog.Storage

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)

    stub_device_supports_download()

    stub(Storage, :create_presigned_urls, fn path ->
      {:ok,
       %{
         put_url: "https://storage.test/put/#{path}",
         get_url: "https://storage.test/get/#{path}"
       }}
    end)

    stub(AstarteFileUploadRequest, :request_upload, fn _client, _device_id, _request_data ->
      :ok
    end)

    %{tenant: tenant, device: device}
  end

  defp stub_device_supports_download do
    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok,
       %DeviceStatus{
         introspection: %{
           "io.edgehog.devicemanager.fileTransfer.DeviceToServer" => %InterfaceVersion{
             major: 0,
             minor: 1
           },
           "io.edgehog.devicemanager.fileTransfer.Progress" => %InterfaceVersion{
             major: 0,
             minor: 1
           },
           "io.edgehog.devicemanager.fileTransfer.Response" => %InterfaceVersion{
             major: 0,
             minor: 1
           }
         }
       }}
    end)

    stub(FileTransferCapabilities, :get, fn _client, _device_id ->
      {:ok,
       %FileTransferCapabilities{
         unix_permissions: true,
         server_to_device: %{storage: [], streaming: nil, filesystem: nil},
         device_to_server: %{storage: [], streaming: nil, filesystem: nil}
       }}
    end)
  end

  defp deployed_file_bind(tenant, device, attrs \\ %{}) do
    container = container_fixture(tenant: tenant)
    file_mount = file_mount_fixture(tenant: tenant, container_id: container.id)

    container_deployment =
      container_deployment_fixture(
        tenant: tenant,
        device_id: device.id,
        container_id: container.id
      )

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
      file_name: "app.conf",
      uploaded: true,
      state: :available
    }

    file_bind =
      FileBind
      |> Ash.Changeset.for_create(:create_fixture, Map.merge(base_attrs, attrs), tenant: tenant)
      |> Ash.create!()

    %{file_bind: file_bind, initial_fdr: initial_fdr}
  end

  describe "target resolution and FileUploadRequest creation" do
    test "prefers target_file_id over file_download_request_id for post-MoveFile binds", %{
      tenant: tenant,
      device: device
    } do
      target_id = Ash.UUIDv7.generate()

      %{file_bind: file_bind} =
        deployed_file_bind(tenant, device, %{target_file_id: target_id})

      expect(Storage, :create_presigned_urls, fn path ->
        assert path =~ "uploads/tenants/#{tenant.tenant_id}/file_upload_requests/"

        {:ok,
         %{
           put_url: "https://storage.test/put/#{path}",
           get_url: "https://storage.test/get/#{path}"
         }}
      end)

      expect(AstarteFileUploadRequest, :request_upload, fn _client, device_id, request_data ->
        assert device_id == device.device_id

        assert %RequestData{
                 sourceType: :storage,
                 source: ^target_id,
                 encoding: "",
                 progress: true
               } = request_data

        :ok
      end)

      assert {:ok, %FileUploadRequest{} = upload_request} =
               Files.download_file_bind(file_bind.id, tenant: tenant)

      assert upload_request.source_type == :storage
      assert upload_request.source == target_id
      assert is_nil(upload_request.encoding)
      assert upload_request.progress_tracked == true
      assert upload_request.device_id == device.id
      assert upload_request.url =~ "uploads/tenants/#{tenant.tenant_id}/file_upload_requests/"
    end

    test "falls back to file_download_request_id when target_file_id is nil", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: file_bind, initial_fdr: initial_fdr} =
        deployed_file_bind(tenant, device, %{target_file_id: nil})

      expected_source = initial_fdr.id

      expect(AstarteFileUploadRequest, :request_upload, fn _client, _device_id, request_data ->
        assert %RequestData{sourceType: :storage, source: ^expected_source} = request_data
        :ok
      end)

      assert {:ok, %FileUploadRequest{} = upload_request} =
               Files.download_file_bind(file_bind.id, tenant: tenant)

      assert upload_request.source == expected_source
    end

    test "falls back to device_file.file_id for DeviceFile-backed binds", %{
      tenant: tenant,
      device: device
    } do
      device_file = device_file_fixture(tenant: tenant, device_id: device.id)

      %{file_bind: file_bind} =
        deployed_file_bind(tenant, device, %{
          target_file_id: nil,
          file_download_request_id: nil,
          device_file_id: device_file.id,
          uploaded: false
        })

      expected_source = device_file.file_id

      expect(AstarteFileUploadRequest, :request_upload, fn _client, _device_id, request_data ->
        assert %RequestData{sourceType: :storage, source: ^expected_source} = request_data
        :ok
      end)

      assert {:ok, %FileUploadRequest{} = upload_request} =
               Files.download_file_bind(file_bind.id, tenant: tenant)

      assert upload_request.source == expected_source
    end

    test "works when tenant is passed as a raw tenant_id integer", %{
      tenant: tenant,
      device: device
    } do
      %{file_bind: file_bind, initial_fdr: initial_fdr} = deployed_file_bind(tenant, device)

      assert {:ok, %FileUploadRequest{} = upload_request} =
               Files.download_file_bind(file_bind.id, tenant: tenant.tenant_id)

      assert upload_request.source == initial_fdr.id
    end
  end

  describe "validation and error handling" do
    test "rejects binds whose state is not :available", %{tenant: tenant, device: device} do
      for state <- [:unavailable, :created, :sent, :error] do
        %{file_bind: file_bind} = deployed_file_bind(tenant, device, %{state: state})

        assert {:error, error} = Files.download_file_bind(file_bind.id, tenant: tenant)
        assert Exception.message(error) =~ "must be available on the device"
      end
    end

    test "rejects when device lacks :file_transfer_read capability", %{
      tenant: tenant,
      device: device
    } do
      stub(DeviceStatus, :get, fn _client, _device_id ->
        {:ok, %DeviceStatus{introspection: %{}}}
      end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      assert {:error, error} = Files.download_file_bind(file_bind.id, tenant: tenant)
      assert Exception.message(error) =~ "file_transfer_read"
    end

    test "rejects when device_to_server storage capability is nil", %{
      tenant: tenant,
      device: device
    } do
      stub(FileTransferCapabilities, :get, fn _client, _device_id ->
        {:ok,
         %FileTransferCapabilities{
           unix_permissions: true,
           server_to_device: %{storage: [], streaming: nil, filesystem: nil},
           device_to_server: %{storage: nil, streaming: nil, filesystem: []}
         }}
      end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      assert {:error, error} = Files.download_file_bind(file_bind.id, tenant: tenant)
      assert Exception.message(error) =~ "file_transfer_read"
    end

    test "rejects when bind has no resolvable target file", %{tenant: tenant, device: device} do
      %{file_bind: file_bind} =
        deployed_file_bind(tenant, device, %{
          target_file_id: nil,
          file_download_request_id: nil,
          device_file_id: nil
        })

      assert {:error, error} = Files.download_file_bind(file_bind.id, tenant: tenant)
      assert Exception.message(error) =~ "no resolvable target file"
    end

    test "propagates Astarte API errors", %{tenant: tenant, device: device} do
      expect(AstarteFileUploadRequest, :request_upload, fn _client, _device_id, _request_data ->
        {:error, %APIError{status: 500, response: "Internal Server Error"}}
      end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      assert {:error, error} = Files.download_file_bind(file_bind.id, tenant: tenant)
      assert Exception.message(error) =~ "500"
    end
  end

  describe "audit logging and transaction hooks" do
    test "records an Ash.Audit event for :from_file_bind", %{tenant: tenant, device: device} do
      stub(Config, :audit_store_events?, fn -> true end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      assert {:ok, %FileUploadRequest{}} =
               Files.download_file_bind(file_bind.id, tenant: tenant)

      audit_events = Ash.read!(AuditEvent, tenant: tenant)
      messages = Enum.map(audit_events, & &1.message)

      assert "Running #{FileUploadRequest}.from_file_bind" in messages
    end

    test "emits zero Ash transaction-hook warnings", %{tenant: tenant, device: device} do
      prev = Application.get_env(:ash, :warn_on_transaction_hooks?)
      Application.put_env(:ash, :warn_on_transaction_hooks?, true)

      on_exit(fn ->
        if is_nil(prev) do
          Application.delete_env(:ash, :warn_on_transaction_hooks?)
        else
          Application.put_env(:ash, :warn_on_transaction_hooks?, prev)
        end
      end)

      %{file_bind: file_bind} = deployed_file_bind(tenant, device)

      log =
        capture_log(fn ->
          assert {:ok, %FileUploadRequest{}} =
                   Files.download_file_bind(file_bind.id, tenant: tenant)
        end)

      refute log =~ "after_transaction"
      refute log =~ "warn_on_transaction_hooks"
    end
  end
end
