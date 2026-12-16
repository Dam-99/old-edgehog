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

defmodule Edgehog.Campaigns.CampaignMechanism.Helpers.Property do
  @moduledoc """
  Shared helpers for server-owned property campaigns (`PublicKey` and `ImagePolicy`).
  """

  alias Astarte.Client.APIError
  alias Edgehog.Audit.AuditService
  alias Edgehog.Campaigns
  alias Edgehog.Containers
  alias Edgehog.Error.AstarteAPIError
  alias Edgehog.Error.DeviceOffline

  @doc """
  Checks whether `device` supports `capability` based on its loaded `:capabilities`.

  If `device_status` is unavailable (`nil`), returns `true` so the subsequent
  Astarte request surfaces the real connectivity/API error instead of silently
  skipping the target.
  """
  @spec capability_supported?(map(), atom()) :: boolean()
  def capability_supported?(
        %{device_status: %{introspection: introspection}, capabilities: capabilities},
        capability
      )
      when is_map(introspection) and is_list(capabilities) do
    capability in capabilities
  end

  def capability_supported?(_device, _capability), do: true

  @doc """
  Executes a single-device property operation for a campaign target.
  """
  def execute_property_operation(target, required_capability, send_fun) do
    target =
      Ash.load!(target, [device: [:device_status, :capabilities]], tenant: target.tenant_id)

    device = target.device

    if capability_supported?(device, required_capability) do
      target = Campaigns.update_target_latest_attempt!(target, DateTime.utc_now())

      case send_fun.(device, target.tenant_id) do
        {:ok, _device} ->
          {:ok, Campaigns.mark_target_as_in_progress!(target)}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:ok, :already_in_desired_state}
    end
  end

  @doc """
  Retries a single-device property operation for an in-progress campaign target.
  """
  def retry_property_operation(target, send_fun) do
    target = Ash.load!(target, :device, tenant: target.tenant_id)

    case send_fun.(target.device, target.tenant_id) do
      {:ok, _device} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Returns the `Edgehog.PubSub` topic used for operation timeout notifications.
  """
  @spec timeout_topic(atom(), String.t(), integer()) :: String.t()
  def timeout_topic(mechanism_type, resource_key, device_id) do
    "property_operations:timeout:#{mechanism_type}:#{resource_key}:#{device_id}"
  end

  @doc """
  Subscribes the current process to all given `Edgehog.PubSub` topics.
  """
  @spec subscribe!([String.t()]) :: :ok
  def subscribe!(topics) do
    Enum.each(topics, fn topic ->
      with {:error, reason} <- Phoenix.PubSub.subscribe(Edgehog.PubSub, topic) do
        raise reason
      end
    end)
  end

  @doc """
  Unsubscribes the current process from all given `Edgehog.PubSub` topics.
  """
  @spec unsubscribe([String.t()]) :: :ok
  def unsubscribe(topics) do
    Enum.each(topics, &Phoenix.PubSub.unsubscribe(Edgehog.PubSub, &1))
  end

  @doc """
  Broadcasts a timeout failure notification on the operation's timeout topic.
  """
  def broadcast_timeout(mechanism_type, resource_key, device_id, tenant_id) do
    operation = %{id: device_id, device_id: device_id, tenant_id: tenant_id, reason: :timeout}

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      timeout_topic(mechanism_type, resource_key, device_id),
      {:property_operation_timed_out, operation}
    )

    operation
  end

  @doc """
  Returns `true` if `reason` represents a temporary/retriable error.
  """
  def temporary_error?(reason) do
    case unwrap_error(reason) do
      "connection refused" -> true
      %DeviceOffline{} -> true
      %AstarteAPIError{status: status} when status in 500..599 -> true
      %APIError{status: status} when status in 500..599 -> true
      _ -> false
    end
  end

  @doc """
  Formats a human-readable error message for a failed property operation.
  """
  def error_message(reason, device_id) do
    case unwrap_error(reason) do
      "connection refused" ->
        "Failed to contact Astarte API for device #{device_id}"

      %DeviceOffline{interface: interface} ->
        "Device #{device_id} is offline or missing interface #{interface}"

      %AstarteAPIError{status: status, response: response} ->
        "Device #{device_id} failed Astarte API call: received status #{status} (#{inspect(response)})"

      %APIError{status: status, response: response} ->
        "Device #{device_id} failed Astarte API call: received status #{status} (#{inspect(response)})"

      other ->
        "Device #{device_id} failed with error: #{inspect(other)}"
    end
  end

  @doc """
  Audits a failure for a property operation event or timeout.
  """
  def format_operation_failure_log(mechanism, operation) do
    detail =
      cond do
        Map.get(operation, :reason) == :timeout -> "timed out"
        is_binary(Map.get(operation, :message)) and operation.message != "" -> operation.message
        true -> inspect(Map.get(operation, :status, :error))
      end

    AuditService.register_event(
      "Device #{operation.device_id} #{mechanism.type} operation failed: #{detail}",
      :notice,
      nil,
      %{
        mechanism_type: mechanism.type,
        device_id: operation.device_id,
        detail: detail
      },
      tenant: Map.get(operation, :tenant_id)
    )

    :ok
  end

  @doc """
  Destroys the referenced `PublicKey` or `ImagePolicy` if the completed campaign
  is fleet-wide (`channel_id == nil`) and the resource is marked `in_deletion: true`.
  """
  def maybe_destroy_if_in_deletion(:public_key, mechanism, %{channel_id: nil} = campaign) do
    destroy_if_in_deletion(
      mechanism.public_key_id,
      campaign,
      &Containers.fetch_public_key/2,
      &Containers.destroy_public_key/2,
      :public_key
    )
  end

  def maybe_destroy_if_in_deletion(:image_policy, mechanism, %{channel_id: nil} = campaign) do
    destroy_if_in_deletion(
      mechanism.image_policy_id,
      campaign,
      &Containers.fetch_image_policy/2,
      &Containers.destroy_image_policy/2,
      :image_policy
    )
  end

  def maybe_destroy_if_in_deletion(_resource_type, _mechanism, _campaign), do: :ok

  defp destroy_if_in_deletion(resource_id, campaign, fetch_fun, destroy_fun, resource_type) do
    with {:ok, %{in_deletion: true} = record} <-
           fetch_fun.(resource_id, tenant: campaign.tenant_id) do
      case destroy_fun.(record, tenant: campaign.tenant_id) do
        :ok ->
          :ok

        {:error, reason} ->
          AuditService.warning(
            "Could not destroy #{resource_label(resource_type)} #{record.id} after unset campaign #{campaign.id}: #{inspect(reason)}",
            tenant: campaign.tenant_id,
            metadata: %{
              campaign_id: campaign.id,
              resource_type: Atom.to_string(resource_type),
              resource_id: record.id,
              error: inspect(reason)
            }
          )
      end
    end

    :ok
  end

  defp resource_label(:public_key), do: "public key"
  defp resource_label(:image_policy), do: "image policy"

  @doc """
  Tracks handled device IDs in `data.context` so duplicate PubSub acknowledgements
  (e.g., receiving both `Available*` and `*Event` for the same device) are ignored.
  """
  def record_terminal_outcome(data, device_id, event_type, payload) do
    handled = Map.get(data.context || %{}, :handled_devices, MapSet.new())

    if MapSet.member?(handled, device_id) do
      :already_handled
    else
      new_context = Map.put(data.context || %{}, :handled_devices, MapSet.put(handled, device_id))
      operation = Map.put(payload, :id, device_id)
      {:ok, %{data | context: new_context}, {event_type, operation}}
    end
  end

  defp unwrap_error(%Ash.Error.Unknown{errors: [first | _]}), do: unwrap_error(first)
  defp unwrap_error(%Ash.Error.Invalid{errors: [first | _]}), do: unwrap_error(first)
  defp unwrap_error(%Ash.Error.Unknown.UnknownError{error: inner}), do: unwrap_error(inner)
  defp unwrap_error(other), do: other
end
