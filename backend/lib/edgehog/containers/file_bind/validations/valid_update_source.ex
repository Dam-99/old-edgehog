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

defmodule Edgehog.Containers.FileBind.Validations.ValidUpdateSource do
  @moduledoc false
  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, _context) do
    file_id = Ash.Changeset.get_argument(changeset, :file_id)
    storage_key = Ash.Changeset.get_argument(changeset, :storage_key)
    file_name = Ash.Changeset.get_argument(changeset, :file_name)
    digest = Ash.Changeset.get_argument(changeset, :digest)
    size = Ash.Changeset.get_argument(changeset, :uncompressed_file_size_bytes)

    has_repo_file = not is_nil(file_id)
    has_upload_fields = Enum.any?([storage_key, file_name, digest, size], &(not is_nil(&1)))

    case {has_repo_file, has_upload_fields} do
      {true, false} ->
        :ok

      {false, true} ->
        validate_upload_fields(changeset, storage_key, file_name, digest, size)

      {true, true} ->
        {:error, message: "provide either a repository fileId or upload fields, not both"}

      {false, false} ->
        {:error, message: "either a repository fileId or upload fields must be provided"}
    end
  end

  defp validate_upload_fields(changeset, storage_key, file_name, digest, size) do
    cond do
      is_nil(storage_key) ->
        {:error, field: :storage_key, message: "is required when uploading a replacement file"}

      not is_nil(changeset.data.storage_key) and storage_key == changeset.data.storage_key ->
        {:error,
         field: :storage_key, message: "must be a new storage key distinct from the current one"}

      is_nil(file_name) ->
        {:error, field: :file_name, message: "is required when uploading a replacement file"}

      is_nil(digest) ->
        {:error, field: :digest, message: "is required when uploading a replacement file"}

      is_nil(size) ->
        {:error,
         field: :uncompressed_file_size_bytes,
         message: "is required when uploading a replacement file"}

      true ->
        :ok
    end
  end
end
