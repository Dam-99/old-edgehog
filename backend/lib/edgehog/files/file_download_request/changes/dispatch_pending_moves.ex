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

defmodule Edgehog.Files.FileDownloadRequest.Changes.DispatchPendingMoves do
  @moduledoc """
  Dispatches or fails any pending `FileMoveRequest`s linked to a
  `FileDownloadRequest` once the download reaches a terminal state.
  """
  use Ash.Resource.Change

  alias Edgehog.Containers
  alias Edgehog.Files
  alias Edgehog.Files.FileMoveRequest

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    opts = Ash.Scope.to_opts(context)

    Ash.Changeset.after_transaction(changeset, fn _changeset, result ->
      handle_result(result, opts)
    end)
  end

  defp handle_result({:ok, %{status: status} = fdr} = result, opts)
       when status in [:completed, :failed] do
    case Ash.load(fdr, [:tenant, pending_move_requests: [:file_bind_update]], opts) do
      {:ok, %{pending_move_requests: []}} ->
        result

      {:ok, loaded_fdr} ->
        dispatch_moves(loaded_fdr, status, opts)
        result

      _ ->
        result
    end
  end

  defp handle_result(result, _opts), do: result

  defp dispatch_moves(
         %{pending_move_requests: move_requests, tenant: tenant_struct},
         :completed,
         opts
       ) do
    Enum.each(move_requests, fn fmr ->
      with %{status: :downloading} = update <- fmr.file_bind_update do
        _ = Containers.mark_file_bind_update_as_moving(update, opts)
      end

      case FileMoveRequest.Provisioner.provision(fmr, tenant_struct) do
        {:ok, _pid} ->
          :ok

        {:error, reason} ->
          _ =
            Files.mark_file_move_request_as_failed(
              fmr,
              %{response_messages: ["Failed to start file move provisioner: #{inspect(reason)}"]},
              opts
            )
      end
    end)
  end

  defp dispatch_moves(%{pending_move_requests: move_requests} = fdr, :failed, opts) do
    error_message = format_download_error(fdr)

    Enum.each(move_requests, fn fmr ->
      _ = Files.mark_file_move_request_as_failed(fmr, %{response_messages: [error_message]}, opts)
    end)
  end

  defp format_download_error(fdr) do
    code = if is_integer(fdr.response_code), do: " (code #{fdr.response_code})", else: ""

    msg =
      if is_binary(fdr.response_message) and fdr.response_message != "",
        do: ": #{fdr.response_message}",
        else: ""

    "File download failed#{code}#{msg}"
  end
end
