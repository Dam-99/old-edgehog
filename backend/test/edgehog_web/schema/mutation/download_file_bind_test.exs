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

defmodule EdgehogWeb.Schema.Mutation.DownloadFileBindTest do
  use EdgehogWeb.GraphqlCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures

  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.FileTransferCapabilities
  alias Edgehog.Astarte.Device.FileUploadRequest, as: AstarteFileUploadRequest
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Containers.FileBind
  alias Edgehog.Storage

  setup %{tenant: tenant} do
    device = device_fixture(tenant: tenant)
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

    file_bind =
      FileBind
      |> Ash.Changeset.for_create(
        :create_fixture,
        %{
          container_deployment_id: container_deployment.id,
          device_id: device.id,
          file_mount_id: file_mount.id,
          file_download_request_id: initial_fdr.id,
          file_name: "app.conf",
          uploaded: true,
          state: :available
        },
        tenant: tenant
      )
      |> Ash.create!()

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

    stub(Storage, :create_presigned_urls, fn path ->
      {:ok,
       %{
         put_url: "https://storage.test/put/#{path}",
         get_url: "https://storage.test/get/#{path}"
       }}
    end)

    stub(Storage, :read_presigned_url, fn path ->
      {:ok, %{get_url: "https://storage.test/get/#{path}"}}
    end)

    stub(AstarteFileUploadRequest, :request_upload, fn _client, _device_id, _request_data ->
      :ok
    end)

    %{device: device, file_bind: file_bind, initial_fdr: initial_fdr}
  end

  describe "downloadFileBind mutation" do
    test "creates a storage FileUploadRequest for an available file bind", %{
      tenant: tenant,
      file_bind: file_bind,
      initial_fdr: initial_fdr
    } do
      result =
        download_file_bind_mutation(
          tenant: tenant,
          file_bind_id: AshGraphql.Resource.encode_relay_id(file_bind)
        )

      payload = extract_result!(result, "downloadFileBind")

      assert is_binary(payload["id"])
      assert payload["sourceType"] == "STORAGE"
      assert payload["source"] == initial_fdr.id
      assert is_nil(payload["encoding"])
      assert payload["progressTracked"] == true
      assert payload["status"] == "PENDING"
      assert payload["getPresignedUrl"] =~ "https://storage.test/get/"

      assert {:ok, %{id: request_id}} = AshGraphql.Resource.decode_relay_id(payload["id"])
      assert Edgehog.Files.fetch_file_upload_request!(request_id, tenant: tenant).status == :sent
    end

    test "returns error for non-existing file bind", %{tenant: tenant} do
      fake_id = AshGraphql.Resource.encode_relay_id(%FileBind{id: Ash.UUIDv7.generate()})

      result = download_file_bind_mutation(tenant: tenant, file_bind_id: fake_id)

      assert %{code: "not_found"} = extract_error!(result, "downloadFileBind")
    end

    test "returns error when file bind is not available", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      {:ok, unavailable_bind} =
        Edgehog.Containers.mark_file_bind_as_unavailable(file_bind, tenant: tenant)

      result =
        download_file_bind_mutation(
          tenant: tenant,
          file_bind_id: AshGraphql.Resource.encode_relay_id(unavailable_bind)
        )

      assert %{message: message} = extract_error!(result, "downloadFileBind")
      assert message =~ "must be available on the device"
    end

    test "returns error when device lacks :file_transfer_read capability", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      stub(DeviceStatus, :get, fn _client, _device_id ->
        {:ok, %DeviceStatus{introspection: %{}}}
      end)

      result =
        download_file_bind_mutation(
          tenant: tenant,
          file_bind_id: AshGraphql.Resource.encode_relay_id(file_bind)
        )

      assert %{message: message} = extract_error!(result, "downloadFileBind")
      assert message =~ "file_transfer_read"
    end
  end

  defp download_file_bind_mutation(opts) do
    default_document = """
    mutation DownloadFileBind($input: DownloadFileBindInput!) {
      downloadFileBind(input: $input) {
        result {
          id
          source
          sourceType
          encoding
          progressTracked
          status
          progressPercentage
          getPresignedUrl
          responseCode
          responseMessage
        }
        errors {
          fields
          message
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    {file_bind_id, opts} = Keyword.pop!(opts, :file_bind_id)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema,
      variables: %{"input" => %{"fileBindId" => file_bind_id}},
      context: %{tenant: tenant, actor: %{}}
    )
  end

  defp extract_result!(result, operation_key) do
    refute Map.get(result, :errors)
    assert %{data: %{^operation_key => %{"result" => payload}}} = result
    assert payload
    payload
  end

  defp extract_error!(result, operation_key) do
    assert is_nil(result[:data][operation_key]["result"])
    assert %{errors: [error | _]} = result
    error
  end
end
