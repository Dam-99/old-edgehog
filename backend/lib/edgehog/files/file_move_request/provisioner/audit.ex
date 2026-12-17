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

defmodule Edgehog.Files.FileMoveRequest.Provisioner.Audit do
  @moduledoc false
  use Edgehog.Provisioner.Audit

  alias Edgehog.Audit.AuditService
  alias Edgehog.Files
  alias Edgehog.Files.FileMoveRequest.Provisioner.Core

  @impl Edgehog.Provisioner.Audit.Behaviour
  def api_error(resource, error, tenant) do
    {log_level, message} =
      if Core.temporary_error?(error) do
        {:warning,
         "Error while sending the file move request #{resource.id}: #{inspect(error)}. The operation will be retried shortly."}
      else
        {:error,
         "Unrecoverable error while sending the file move request #{resource.id}: #{inspect(error)}. Terminating."}
      end

    AuditService.register_event(
      message,
      log_level,
      nil,
      %{
        resource_type: "file_move_request",
        resource_id: resource.id,
        error: inspect(error)
      },
      tenant: tenant
    )
  end

  @impl Edgehog.Provisioner.Audit.Behaviour
  def provisioning_completed(resource, context, _started_at, retries, _result) do
    tenant = Keyword.fetch!(context, :tenant)

    AuditService.info(
      "File move request #{resource.id} finished after #{retries} retries.",
      tenant: tenant,
      metadata: %{
        resource_type: "file_move_request",
        resource_id: resource.id,
        retries: retries
      }
    )
  end

  @impl Edgehog.Provisioner.Audit.Behaviour
  def provisioning_failed(resource, context, _started_at, retries, reason) do
    tenant = Keyword.fetch!(context, :tenant)

    AuditService.info(
      "Provisioner for file move request #{resource.id} gave up with reason #{inspect(reason)}.",
      tenant: tenant,
      metadata: %{
        resource_type: "file_move_request",
        resource_id: resource.id,
        retries: retries,
        reason: inspect(reason)
      }
    )

    fail_if_non_terminal(resource, reason, tenant)
  end

  defp fail_if_non_terminal(resource, reason, tenant) do
    file_move_request = Files.fetch_file_move_request(resource.id, tenant: tenant)

    with {:ok, %{status: status} = file_move_request} <- file_move_request do
      if status not in [:completed, :failed] do
        _ =
          Files.mark_file_move_request_as_failed(
            file_move_request,
            %{response_messages: [format_reason(reason)]},
            tenant: tenant
          )
      end
    end

    :ok
  end

  defp format_reason(:device_offline), do: "File move provisioning failed: device is offline"
  defp format_reason(:timeout_hit), do: "File move provisioning failed: operation timed out"

  defp format_reason(:max_retries),
    do: "File move provisioning failed: maximum retries exceeded"

  defp format_reason(:unsolvable_api_error),
    do: "File move provisioning failed: unrecoverable Astarte API error"

  defp format_reason(reason), do: "File move provisioning failed: #{inspect(reason)}"
end
