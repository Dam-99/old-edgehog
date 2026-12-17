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

defmodule EdgehogWeb.Schema.Mutation.UpdateFileBindTest do
  use EdgehogWeb.GraphqlCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures

  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.FileTransferCapabilities
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Containers.FileBind
  alias Edgehog.Files.FileDownloadRequest.Provisioner, as: DownloadProvisioner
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
          file_name: "initial.conf",
          uploaded: true,
          file_mode: 0o644,
          user_id: 0,
          group_id: 0,
          state: :available
        },
        tenant: tenant
      )
      |> Ash.create!()

    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok,
       %DeviceStatus{
         introspection: %{
           "io.edgehog.devicemanager.storage.MoveFile" => %InterfaceVersion{major: 0, minor: 1},
           "io.edgehog.devicemanager.storage.Response" => %InterfaceVersion{major: 0, minor: 2}
         }
       }}
    end)

    stub(FileTransferCapabilities, :get, fn _client, _device_id ->
      {:ok,
       %FileTransferCapabilities{
         unix_permissions: true,
         server_to_device: %{storage: [], streaming: nil, filesystem: nil},
         device_to_server: %{storage: nil, streaming: nil, filesystem: nil}
       }}
    end)

    stub(DownloadProvisioner, :provision, fn _fdr, _tenant -> {:ok, self()} end)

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

    %{device: device, file_bind: file_bind}
  end

  describe "fileBind replacementUpload field" do
    test "returns presigned upload URL and versioned storageKey", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      result =
        replacement_upload_query(
          tenant: tenant,
          id: AshGraphql.Resource.encode_relay_id(file_bind)
        )

      payload = extract_result!(result, "fileBind")["replacementUpload"]

      assert is_binary(payload["storageKey"])
      assert {:ok, _} = Ecto.UUID.cast(payload["storageKey"])
      assert payload["uploadUrl"] =~ "/file_binds/#{file_bind.id}/#{payload["storageKey"]}"
    end

    test "returns nil for non-existing file bind", %{tenant: tenant} do
      fake_id =
        AshGraphql.Resource.encode_relay_id(%FileBind{id: Ash.UUIDv7.generate()})

      result = replacement_upload_query(tenant: tenant, id: fake_id)

      refute Map.get(result, :errors)
      assert %{data: %{"fileBind" => nil}} = result
    end
  end

  describe "updateFileBind mutation" do
    test "initiates replacement from uploaded storageKey and returns latestUpdate", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      storage_key = Ash.UUIDv7.generate()

      result =
        update_file_bind_mutation(
          tenant: tenant,
          id: AshGraphql.Resource.encode_relay_id(file_bind),
          input: %{
            "storageKey" => storage_key,
            "fileName" => "updated.conf",
            "uncompressedFileSizeBytes" => 64,
            "digest" => unique_file_digest(),
            "encoding" => "",
            "fileMode" => 0o600
          }
        )

      bind_data = extract_result!(result, "updateFileBind")

      assert bind_data["id"] == AshGraphql.Resource.encode_relay_id(file_bind)
      assert bind_data["fileName"] == "initial.conf"
      assert bind_data["latestUpdate"]["status"] == "DOWNLOADING"
      assert bind_data["latestUpdate"]["fileName"] == "updated.conf"
      assert bind_data["latestUpdate"]["errorMessage"] == nil
    end

    test "initiates replacement from repository fileId", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      repo_file = file_fixture(tenant: tenant, name: "repo-config.yaml")

      result =
        update_file_bind_mutation(
          tenant: tenant,
          id: AshGraphql.Resource.encode_relay_id(file_bind),
          input: %{
            "fileId" => AshGraphql.Resource.encode_relay_id(repo_file)
          }
        )

      bind_data = extract_result!(result, "updateFileBind")

      assert bind_data["latestUpdate"]["status"] == "DOWNLOADING"
      assert bind_data["latestUpdate"]["fileName"] == "repo-config.yaml"
    end

    test "returns error when neither fileId nor upload fields are provided", %{
      tenant: tenant,
      file_bind: file_bind
    } do
      result =
        update_file_bind_mutation(
          tenant: tenant,
          id: AshGraphql.Resource.encode_relay_id(file_bind),
          input: %{}
        )

      assert %{message: message} = extract_error!(result, "updateFileBind")
      assert message =~ "either a repository fileId or upload fields must be provided"
    end
  end

  defp replacement_upload_query(opts) do
    default_document = """
    query GetFileBindReplacementUpload($id: ID!) {
      fileBind(id: $id) {
        id
        replacementUpload {
          uploadUrl
          storageKey
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    {id, opts} = Keyword.pop!(opts, :id)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema,
      variables: %{"id" => id},
      context: %{tenant: tenant, actor: %{}}
    )
  end

  defp update_file_bind_mutation(opts) do
    default_document = """
    mutation UpdateFileBind($id: ID!, $input: UpdateFileBindInput!) {
      updateFileBind(id: $id, input: $input) {
        result {
          id
          fileName
          latestUpdate {
            id
            status
            fileName
            errorMessage
          }
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    {id, opts} = Keyword.pop!(opts, :id)
    {input, opts} = Keyword.pop!(opts, :input)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema,
      variables: %{"id" => id, "input" => input},
      context: %{tenant: tenant, actor: %{}}
    )
  end

  defp extract_result!(result, "fileBind") do
    refute Map.get(result, :errors)
    assert %{data: %{"fileBind" => payload}} = result
    assert payload
    payload
  end

  defp extract_result!(result, "updateFileBind") do
    refute Map.get(result, :errors)
    assert %{data: %{"updateFileBind" => %{"result" => bind}}} = result
    assert bind
    bind
  end

  defp extract_error!(result, operation_key) do
    assert is_nil(result[:data][operation_key])
    assert %{errors: [error | _]} = result
    error
  end
end
