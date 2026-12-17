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

defmodule Edgehog.Containers.FileBind.Validations.DeviceSupportsFileMove do
  @moduledoc false
  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, %{tenant: tenant}) do
    case Ash.load(changeset.data, [device: [:capabilities]], tenant: tenant) do
      {:ok, %{device: %{capabilities: capabilities}}} when is_list(capabilities) ->
        if :file_transfer_move in capabilities, do: :ok, else: unsupported_error()

      {:error, error} ->
        {:error, error}

      _ ->
        unsupported_error()
    end
  end

  defp unsupported_error do
    {:error,
     field: :device,
     message: "device does not support in-place file bind updates (:file_transfer_move)"}
  end
end
