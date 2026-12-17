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

defmodule Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore do
  @moduledoc """
  Shared `CampaignMechanism.Core` behaviour and macro for server-owned property
  campaigns (`PublicKey` and `ImagePolicy`).
  """

  alias Edgehog.Campaigns
  alias Edgehog.Campaigns.CampaignMechanism.Helpers.Property

  @callback resource_key(mechanism :: struct()) :: String.t()
  @callback dispatch(mechanism :: struct(), device :: map(), tenant_id :: term()) ::
              {:ok, term()} | {:error, term()}

  @doc """
  Returns whether the campaign still has idle targets whose device is currently online.
  """
  @spec has_idle_targets?(term(), Ecto.UUID.t()) :: boolean()
  def has_idle_targets?(tenant_id, campaign_id) do
    campaign_id
    |> Campaigns.fetch_campaign!(tenant: tenant_id, load: [:has_online_idle_targets])
    |> Map.fetch!(:has_online_idle_targets)
  end

  @doc """
  Builds the list of `Edgehog.PubSub` topics for a property campaign operation.
  """
  @spec topics(atom(), module(), module(), String.t(), integer()) :: [String.t()]
  def topics(mechanism_type, status_handler, event_handler, resource_key, device_id) do
    [
      status_handler.topic(device_id, resource_key),
      event_handler.topic(device_id, resource_key),
      Property.timeout_topic(mechanism_type, resource_key, device_id)
    ]
  end

  defmacro __using__(opts) do
    mechanism_type = Keyword.fetch!(opts, :mechanism_type)
    capability = Keyword.fetch!(opts, :capability)
    status_handler = Keyword.fetch!(opts, :status_handler)
    event_handler = Keyword.fetch!(opts, :event_handler)
    load_spec = Keyword.fetch!(opts, :load_spec)
    destroy_in_deletion = Keyword.get(opts, :destroy_in_deletion)

    mark_successful_ast =
      if destroy_in_deletion do
        quote do
          @impl Edgehog.Campaigns.CampaignMechanism.Core
          def mark_campaign_as_successful!(mechanism, campaign, now \\ DateTime.utc_now()) do
            updated_campaign = Any.mark_campaign_as_successful!(mechanism, campaign, now)

            Property.maybe_destroy_if_in_deletion(
              unquote(destroy_in_deletion),
              mechanism,
              updated_campaign
            )

            updated_campaign
          end
        end
      else
        quote do
          @impl Edgehog.Campaigns.CampaignMechanism.Core
          defdelegate mark_campaign_as_successful!(
                        mechanism,
                        campaign,
                        now \\ DateTime.utc_now()
                      ),
                      to: Any
        end
      end

    quote location: :keep do
      @behaviour Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore

      alias Edgehog.Campaigns
      alias Edgehog.Campaigns.CampaignMechanism.Core.Any
      alias Edgehog.Campaigns.CampaignMechanism.Helpers.Property
      alias Edgehog.Campaigns.CampaignMechanism.Helpers.PropertyCore

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def get_operation_id(_mechanism, target), do: target.device_id

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def mark_operation_as_timed_out!(mechanism, device_id, tenant_id) do
        Property.broadcast_timeout(
          unquote(mechanism_type),
          resource_key(mechanism),
          device_id,
          tenant_id
        )
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def subscribe_to_operation_updates!(mechanism, device_id) do
        unquote(mechanism_type)
        |> PropertyCore.topics(
          unquote(status_handler),
          unquote(event_handler),
          resource_key(mechanism),
          device_id
        )
        |> Property.subscribe!()
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def unsubscribe_to_operation_updates!(mechanism, device_id) do
        unquote(mechanism_type)
        |> PropertyCore.topics(
          unquote(status_handler),
          unquote(event_handler),
          resource_key(mechanism),
          device_id
        )
        |> Property.unsubscribe()
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def fetch_next_valid_target(_mechanism, campaign_id, tenant_id) do
        Campaigns.fetch_next_valid_target(campaign_id, tenant: tenant_id)
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def list_in_progress_targets(_mechanism, tenant_id, campaign_id) do
        Campaigns.list_in_progress_targets!(campaign_id, tenant: tenant_id)
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def do_operation(mechanism, target) do
        Property.execute_property_operation(target, unquote(capability), fn device, tenant_id ->
          dispatch(mechanism, device, tenant_id)
        end)
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def retry_operation(mechanism, target) do
        Property.retry_property_operation(target, fn device, tenant_id ->
          dispatch(mechanism, device, tenant_id)
        end)
      end

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def get_mechanism(_mechanism, campaign) do
        campaign
        |> Ash.load!(campaign_mechanism: unquote(load_spec))
        |> Map.get(:campaign_mechanism)
        |> Map.get(:value)
      end

      unquote(mark_successful_ast)

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def temporary_error?(_mechanism, reason), do: Property.temporary_error?(reason)

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def error_message(_mechanism, reason, device_id),
        do: Property.error_message(reason, device_id)

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def format_operation_failure_log(mechanism, operation),
        do: Property.format_operation_failure_log(mechanism, operation)

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_campaign!(mechanism, tenant_id, campaign_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate mark_campaign_in_progress!(mechanism, campaign, now \\ DateTime.utc_now()),
        to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate mark_campaign_as_failed!(mechanism, campaign, now \\ DateTime.utc_now()),
        to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate mark_campaign_as_paused!(mechanism, campaign), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_campaign_status(mechanism, campaign), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_target_count(mechanism, tenant_id, campaign_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_failed_target_count(mechanism, tenant_id, campaign_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_in_progress_target_count(mechanism, tenant_id, campaign_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate available_slots(mechanism, in_progress_count), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      def has_idle_targets?(_mechanism, tenant_id, campaign_id),
        do: PropertyCore.has_idle_targets?(tenant_id, campaign_id)

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_target!(mechanism, tenant_id, target_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate get_target_for_operation!(mechanism, tenant_id, campaign_id, device_id), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate mark_target_as_failed!(mechanism, target, now \\ DateTime.utc_now()), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate mark_target_as_successful!(mechanism, target, now \\ DateTime.utc_now()),
        to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate update_target_latest_attempt(mechanism, target, now \\ DateTime.utc_now()),
        to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate pending_request_timeout_ms(mechanism, target, now \\ DateTime.utc_now()),
        to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate can_retry?(mechanism, target), to: Any

      @impl Edgehog.Campaigns.CampaignMechanism.Core
      defdelegate increase_retry_count!(mechanism, target), to: Any
    end
  end
end
