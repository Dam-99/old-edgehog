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

defmodule Edgehog.Files.FileMoveRequest.ManualActions.SendFileMoveRequest do
  @moduledoc false
  use Ash.Resource.Actions.Implementation

  alias Edgehog.Astarte.Device
  alias Edgehog.Astarte.Device.FileMoveRequest.RequestData
  alias Edgehog.Error.AstarteAPIError
  alias Edgehog.Files

  @interface "io.edgehog.devicemanager.storage.MoveFile"

  @file_move_request_module Application.compile_env(
                              :edgehog,
                              :astarte_file_move_request_module,
                              Device.FileMoveRequest
                            )

  @impl Ash.Resource.Actions.Implementation
  def run(input, _opts, context) do
    opts = Ash.Scope.to_opts(context)

    file_move_request =
      Ash.load!(
        input.arguments.file_move_request,
        [device: [:device_id, :appengine_client]],
        Keyword.put(opts, :reuse_values?, true)
      )

    %{
      id: file_move_request_id,
      source_file_id: source_file_id,
      destination_file_id: destination_file_id,
      force: force,
      device: %{
        device_id: device_id,
        appengine_client: client
      }
    } = file_move_request

    request_data = %RequestData{
      id: file_move_request_id,
      source: source_file_id,
      destination: destination_file_id,
      force: force
    }

    case @file_move_request_module.request_move(client, device_id, request_data) do
      {:error, %Astarte.Client.APIError{} = api_error} ->
        reason =
          AstarteAPIError.exception(
            status: api_error.status,
            response: api_error.response,
            device_id: device_id,
            interface: @interface
          )

        {:error, reason}

      {:error, reason} ->
        {:error, reason}

      result ->
        _ = Files.set_file_move_status(file_move_request, %{status: :sent}, opts)

        result
    end
  end
end
