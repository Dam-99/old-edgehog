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

defmodule Edgehog.Files.FileMoveRequest.Changes.HandleMoveResponse do
  @moduledoc false
  use Ash.Resource.Change

  alias Edgehog.Containers
  alias Edgehog.Containers.FileBind.Update, as: FileBindUpdate

  @impl Ash.Resource.Change
  def change(changeset, _opts, context) do
    opts = Ash.Scope.to_opts(context)

    Ash.Changeset.after_transaction(changeset, fn _changeset, result ->
      handle_result(result, opts)
    end)
  end

  defp handle_result({:ok, %{status: status} = file_move_request} = result, opts)
       when status in [:completed, :failed] do
    with {:ok, loaded} <- Ash.load(file_move_request, :file_bind_update, opts) do
      handle_loaded_result(loaded, opts)
    end

    result
  end

  defp handle_result(result, _opts), do: result

  defp handle_loaded_result(%{status: :completed} = loaded, opts) do
    with %FileBindUpdate{status: update_status} = update
         when update_status in [:downloading, :moving] <- loaded.file_bind_update do
      _ = Containers.complete_file_bind_update(update, opts)
    end

    :ok
  end

  defp handle_loaded_result(%{status: :failed} = loaded, opts) do
    with %FileBindUpdate{status: update_status} = update
         when update_status in [:downloading, :moving] <- loaded.file_bind_update do
      error_message = format_move_error(loaded)
      _ = Containers.fail_file_bind_update(update, %{error_message: error_message}, opts)
    end

    :ok
  end

  defp format_move_error(%{response_code: code, response_messages: messages})
       when is_list(messages) and messages != [] do
    joined = Enum.join(messages, "; ")

    if is_integer(code) do
      "File move failed (code #{code}): #{joined}"
    else
      joined
    end
  end

  defp format_move_error(%{response_code: code}) when is_integer(code) do
    "File move failed with code #{code}"
  end

  defp format_move_error(_file_move_request), do: "File move failed"
end
