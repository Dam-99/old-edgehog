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

defmodule Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyExecutor do
  @moduledoc """
  Shared `LazyBatch` executor behaviour and macro for server-owned property
  campaigns (`PublicKey` and `ImagePolicy`).
  """

  alias Edgehog.Campaigns.CampaignMechanism.Helpers.Property
  alias Edgehog.Campaigns.Executors.Lazy.LazyBatch

  @callback classify_event(message :: term()) ::
              {:operation_success | :operation_failure_event, term(), map()} | :ignore

  @pauseable_states [
    :execution,
    :wait_for_available_slot,
    :wait_for_target,
    :wait_for_campaign_completion
  ]

  @doc """
  Handles `:info` messages for property campaign `LazyBatch` executors, delegating
  mechanism-specific PubSub event classification to `module.classify_event/1`.
  """
  @spec handle_info(term(), atom(), struct(), module()) ::
          :gen_statem.event_handler_result(:state_enter)
  def handle_info(:start_execution, :wait_for_start_execution, data, _module) do
    {:next_state, :initialization, data, LazyBatch.internal_event(:init_data)}
  end

  def handle_info(
        {:property_operation_timed_out, %{device_id: device_id} = op},
        _state,
        data,
        _module
      ) do
    emit_outcome(data, device_id, :operation_failure_event, op)
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{topic: "campaigns:" <> _id, event: "pause"},
        state,
        data,
        _module
      )
      when state in @pauseable_states do
    {:next_state, :wait_for_campaign_paused, data, []}
  end

  def handle_info(message, _state, data, module) do
    case module.classify_event(message) do
      {event_type, device_id, payload}
      when event_type in [:operation_success, :operation_failure_event] ->
        emit_outcome(data, device_id, event_type, payload)

      :ignore ->
        :keep_state_and_data
    end
  end

  defp emit_outcome(data, device_id, event_type, payload) do
    case Property.record_terminal_outcome(data, device_id, event_type, payload) do
      {:ok, new_data, event} ->
        actions = [
          LazyBatch.cancel_retry_timeout(new_data.tenant_id, device_id),
          LazyBatch.internal_event(event)
        ]

        {:keep_state, new_data, actions}

      :already_handled ->
        :keep_state_and_data
    end
  end

  defmacro __using__(_opts) do
    quote location: :keep do
      @behaviour Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyExecutor

      use Edgehog.Campaigns.Executors.Lazy.LazyBatch

      alias Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyExecutor
      alias Edgehog.Campaigns.Executors.Lazy.LazyBatch

      @impl LazyBatch
      def handle_info(message, state, data) do
        PropertyExecutor.handle_info(message, state, data, __MODULE__)
      end
    end
  end
end
