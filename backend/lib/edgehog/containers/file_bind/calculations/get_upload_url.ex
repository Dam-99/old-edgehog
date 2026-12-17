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

defmodule Edgehog.Containers.FileBind.Calculations.GetUploadUrl do
  @moduledoc """
  Returns a presigned PUT URL (and, when `versioned?: true`, a generated
  versioned `storage_key` wrapped in `%UploadUrl{}`) for uploading or replacing
  a container file bind.
  """
  use Ash.Resource.Calculation

  alias Ash.Resource.Calculation
  alias Edgehog.Containers.FileBind.Storage, as: FileBindStorage
  alias Edgehog.Containers.FileBind.Types.UploadUrl

  @option_schema [
    versioned?: [
      type: :boolean,
      default: false
    ]
  ]

  @impl Calculation
  def init(opts), do: Spark.Options.validate(opts, @option_schema)

  @impl Calculation
  def load(_query, opts, _context) do
    if opts[:versioned?], do: [:id], else: [:id, :storage_key]
  end

  @impl Calculation
  def calculate(records, opts, context) do
    tenant_id = extract_tenant_id(context)
    versioned? = opts[:versioned?]

    Enum.map(records, fn file_bind ->
      storage_key = if versioned?, do: Ash.UUIDv7.generate(), else: file_bind.storage_key

      tenant_id
      |> FileBindStorage.file_path(file_bind.id, storage_key)
      |> presigned_upload(storage_key, versioned?)
    end)
  end

  defp presigned_upload(file_path, storage_key, versioned?) do
    case FileBindStorage.create_presigned_urls(file_path) do
      {:ok, %{put_url: put_url}} when versioned? ->
        %UploadUrl{upload_url: put_url, storage_key: storage_key}

      {:ok, %{put_url: put_url}} ->
        put_url

      {:error, _reason} ->
        nil
    end
  end

  defp extract_tenant_id(%{tenant: %{tenant_id: tenant_id}}), do: tenant_id
  defp extract_tenant_id(%{tenant: tenant_id}), do: tenant_id
  defp extract_tenant_id(_), do: nil
end
