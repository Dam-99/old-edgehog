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

defmodule Edgehog.Campaigns.Executors.PropertyCampaignsExecutorTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.CampaignsFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.GroupsFixtures
  import Edgehog.TenantsFixtures

  alias Ecto.Adapters.SQL
  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.ImagePolicy, as: AstarteImagePolicy
  alias Edgehog.Astarte.Device.PublicKey, as: AstartePublicKey
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Campaigns
  alias Edgehog.Campaigns.Campaign
  alias Edgehog.Campaigns.CampaignMechanism.Core
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyAdd
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyUnset
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyUpdate
  alias Edgehog.Campaigns.CampaignMechanism.PublicKeyAdd
  alias Edgehog.Campaigns.CampaignMechanism.PublicKeyUnset
  alias Edgehog.Containers
  alias Edgehog.Triggers.IncomingData.Handlers.AvailableImagePolicies
  alias Edgehog.Triggers.IncomingData.Handlers.AvailablePublicKeys
  alias Edgehog.Triggers.IncomingData.Handlers.ImagePolicyEvent
  alias Edgehog.Triggers.IncomingData.Handlers.PublicKeyEvent

  setup do
    tenant = tenant_fixture()
    realm = realm_fixture(tenant: tenant)
    device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)

    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok, %DeviceStatus{introspection: full_introspection()}}
    end)

    %{tenant: tenant, realm: realm, device: device}
  end

  defp full_introspection do
    %{
      "io.edgehog.devicemanager.PublicKey" => %InterfaceVersion{major: 0, minor: 1},
      "io.edgehog.devicemanager.apps.AvailablePublicKeys" => %InterfaceVersion{
        major: 0,
        minor: 1
      },
      "io.edgehog.devicemanager.apps.PublicKeyEvent" => %InterfaceVersion{major: 0, minor: 1},
      "io.edgehog.devicemanager.apps.ImagePolicy" => %InterfaceVersion{major: 0, minor: 1},
      "io.edgehog.devicemanager.apps.AvailableImagePolicies" => %InterfaceVersion{
        major: 0,
        minor: 1
      },
      "io.edgehog.devicemanager.apps.ImagePolicyEvent" => %InterfaceVersion{major: 0, minor: 1}
    }
  end

  defp create_campaign!(tenant, type, extra_attrs, opts \\ []) do
    mechanism_attrs =
      Map.merge(
        %{
          type: type,
          max_failure_percentage: Keyword.get(opts, :max_failure_percentage, 0.0),
          max_in_progress_operations: Keyword.get(opts, :max_in_progress_operations, 5),
          request_retries: Keyword.get(opts, :request_retries, 0),
          request_timeout_seconds: 30
        },
        extra_attrs
      )

    params = %{
      name: "exec-#{type}-#{System.unique_integer([:positive])}",
      campaign_mechanism: %Ash.Union{type: type, value: mechanism_attrs}
    }

    params =
      case Keyword.get(opts, :channel_id) do
        nil -> params
        channel_id -> Map.put(params, :channel_id, channel_id)
      end

    Campaign
    |> Ash.Changeset.for_create(:create, params, tenant: tenant)
    |> Ash.create!()
  end

  defp start_executor!(executor_mod, tenant, campaign) do
    args = [
      tenant_id: tenant.tenant_id,
      campaign_id: campaign.id,
      wait_for_start_execution: true
    ]

    {:ok, pid} = GenStateMachine.start(executor_mod, args)
    ref = Process.monitor(pid)
    SQL.Sandbox.allow(Edgehog.Repo, self(), pid)
    Mimic.allow(DeviceStatus, self(), pid)
    Mimic.allow(AstartePublicKey, self(), pid)
    Mimic.allow(AstarteImagePolicy, self(), pid)

    send(pid, :start_execution)
    {pid, ref}
  end

  defp wait_for_in_progress_target(pid, tenant, campaign_id, device_id, attempts \\ 40) do
    target =
      Campaigns.fetch_target_by_device_and_campaign!(device_id, campaign_id, tenant: tenant)

    cond do
      target.status == :in_progress ->
        _ = :sys.get_state(pid)
        target

      attempts == 0 ->
        target

      true ->
        Process.sleep(10)
        wait_for_in_progress_target(pid, tenant, campaign_id, device_id, attempts - 1)
    end
  end

  test "PublicKeyAdd.Executor succeeds on PubSub ack and deduplicates double acks", %{
    tenant: tenant,
    device: device
  } do
    public_key = public_key_fixture(tenant: tenant)
    campaign = create_campaign!(tenant, :public_key_add, %{public_key_id: public_key.id})

    parent = self()

    stub(AstartePublicKey, :set, fn _client, _dev_id, _fp, _der ->
      send(parent, :sent)
      :ok
    end)

    {pid, ref} = start_executor!(PublicKeyAdd.Executor, tenant, campaign)

    assert_receive :sent, 1000

    assert wait_for_in_progress_target(pid, tenant, campaign.id, device.id).status ==
             :in_progress

    # Send BOTH AvailablePublicKeys and PublicKeyEvent back-to-back to verify deduplication
    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(device.id, public_key.fingerprint),
      {:public_key_status_updated, %{device_id: device.id, status: :present}}
    )

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      PublicKeyEvent.topic(device.id, public_key.fingerprint),
      {:public_key_event, %{device_id: device.id, status: :created}}
    )

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    reloaded = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert reloaded.status == :finished
    assert reloaded.outcome == :success
  end

  test "PublicKeyUnset.Executor destroys in_deletion key on fleet completion but preserves key on channel-scoped unset",
       %{tenant: tenant, realm: realm, device: device} do
    # 1. Channel-scoped unset preserves cloud resource
    group = device_group_fixture(selector: ~s("tag" in tags), tenant: tenant)
    channel = channel_fixture(target_group_ids: [group.id], tenant: tenant)
    {:ok, _} = Ash.update(device, %{tags: ["tag"]}, action: :add_tags, tenant: tenant)

    pk_keep = public_key_fixture(tenant: tenant)

    channel_campaign =
      create_campaign!(tenant, :public_key_unset, %{public_key_id: pk_keep.id},
        channel_id: channel.id
      )

    parent = self()

    stub(AstartePublicKey, :unset, fn _client, _dev_id, _fp ->
      send(parent, :unset_sent)
      :ok
    end)

    {pid1, ref1} = start_executor!(PublicKeyUnset.Executor, tenant, channel_campaign)
    assert_receive :unset_sent, 1000

    assert wait_for_in_progress_target(pid1, tenant, channel_campaign.id, device.id).status ==
             :in_progress

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(device.id, pk_keep.fingerprint),
      {:public_key_status_updated, %{device_id: device.id, status: :unset}}
    )

    assert_receive {:DOWN, ^ref1, :process, ^pid1, :normal}, 1000
    assert {:ok, _} = Containers.fetch_public_key(pk_keep.id, tenant: tenant)

    # 2. Fleet-wide unset skips offline devices and destroys in_deletion: true key
    _offline_device = device_fixture(realm_id: realm.id, online: false, tenant: tenant)
    pk_delete = public_key_fixture(tenant: tenant)

    pk_delete = Ash.Seed.update!(pk_delete, %{in_deletion: true}, tenant: tenant)

    fleet_campaign = create_campaign!(tenant, :public_key_unset, %{public_key_id: pk_delete.id})

    {pid2, ref2} = start_executor!(PublicKeyUnset.Executor, tenant, fleet_campaign)
    assert_receive :unset_sent, 1000

    assert wait_for_in_progress_target(pid2, tenant, fleet_campaign.id, device.id).status ==
             :in_progress

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(device.id, pk_delete.fingerprint),
      {:public_key_status_updated, %{device_id: device.id, status: :missing}}
    )

    assert_receive {:DOWN, ^ref2, :process, ^pid2, :normal}, 1000
    assert {:error, _} = Containers.fetch_public_key(pk_delete.id, tenant: tenant)
  end

  test "ImagePolicyAdd.Executor fails campaign when device reports Error event", %{
    tenant: tenant,
    device: device
  } do
    policy = image_policy_fixture(tenant: tenant, type: :reject)
    campaign = create_campaign!(tenant, :image_policy_add, %{image_policy_id: policy.id})

    parent = self()

    stub(AstarteImagePolicy, :set, fn _client, _dev_id, _data, _opts ->
      send(parent, :policy_sent)
      :ok
    end)

    {pid, ref} = start_executor!(ImagePolicyAdd.Executor, tenant, campaign)
    assert_receive :policy_sent, 1000

    assert wait_for_in_progress_target(pid, tenant, campaign.id, device.id).status ==
             :in_progress

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      ImagePolicyEvent.topic(device.id, policy.registry_id),
      {:image_policy_event, %{device_id: device.id, status: :error, message: "bad policy"}}
    )

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    reloaded = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert reloaded.status == :finished
    assert reloaded.outcome == :failure
  end

  test "ImagePolicyUpdate.Executor ignores unchanged AvailableImagePolicies :present and completes on ImagePolicyEvent :created",
       %{tenant: tenant, device: device} do
    policy = image_policy_fixture(tenant: tenant, type: :reject)
    campaign = create_campaign!(tenant, :image_policy_update, %{image_policy_id: policy.id})

    parent = self()

    stub(AstarteImagePolicy, :set, fn _client, _dev_id, _data, _opts ->
      send(parent, :policy_updated)
      :ok
    end)

    {pid, ref} = start_executor!(ImagePolicyUpdate.Executor, tenant, campaign)
    assert_receive :policy_updated, 1000

    assert wait_for_in_progress_target(pid, tenant, campaign.id, device.id).status ==
             :in_progress

    # Unchanged :present should NOT complete an update campaign
    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailableImagePolicies.topic(device.id, policy.registry_id),
      {:image_policy_status_updated, %{device_id: device.id, status: :present}}
    )

    refute_receive {:DOWN, ^ref, :process, ^pid, _}, 50
    assert Process.alive?(pid)

    # ImagePolicyEvent :created completes it
    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      ImagePolicyEvent.topic(device.id, policy.registry_id),
      {:image_policy_event, %{device_id: device.id, status: :created}}
    )

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    reloaded = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert reloaded.status == :finished
    assert reloaded.outcome == :success
  end

  test "ImagePolicyUnset.Executor completes on ImagePolicyEvent :removed and destroys in_deletion policy",
       %{tenant: tenant, device: device} do
    policy = image_policy_fixture(tenant: tenant, type: :reject)

    policy = Ash.Seed.update!(policy, %{in_deletion: true}, tenant: tenant)

    campaign = create_campaign!(tenant, :image_policy_unset, %{image_policy_id: policy.id})

    parent = self()

    stub(AstarteImagePolicy, :unset, fn _client, _dev_id, _reg_id, _opts ->
      send(parent, :policy_unset)
      :ok
    end)

    {pid, ref} = start_executor!(ImagePolicyUnset.Executor, tenant, campaign)
    assert_receive :policy_unset, 1000

    assert wait_for_in_progress_target(pid, tenant, campaign.id, device.id).status ==
             :in_progress

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      ImagePolicyEvent.topic(device.id, policy.registry_id),
      {:image_policy_event, %{device_id: device.id, status: :removed}}
    )

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    reloaded = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert reloaded.status == :finished
    assert reloaded.outcome == :success
    assert {:error, _} = Containers.fetch_image_policy(policy.id, tenant: tenant)
  end

  test "PublicKeyAdd.Executor fails target and campaign on operation timeout", %{
    tenant: tenant,
    device: device
  } do
    public_key = public_key_fixture(tenant: tenant)
    campaign = create_campaign!(tenant, :public_key_add, %{public_key_id: public_key.id})

    parent = self()

    stub(AstartePublicKey, :set, fn _client, _dev_id, _fp, _pem ->
      send(parent, :key_sent)
      :ok
    end)

    {pid, ref} = start_executor!(PublicKeyAdd.Executor, tenant, campaign)
    assert_receive :key_sent, 1000

    assert wait_for_in_progress_target(pid, tenant, campaign.id, device.id).status ==
             :in_progress

    # Trigger the exact timeout callback LazyBatch invokes after retries are exhausted
    loaded_mechanism = Core.get_mechanism(campaign.campaign_mechanism.value, campaign)

    Core.mark_operation_as_timed_out!(loaded_mechanism, device.id, tenant.tenant_id)

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    reloaded = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert reloaded.status == :finished
    assert reloaded.outcome == :failure
  end

  test "PublicKeyAdd.Executor supports pause and resume across multiple devices", %{
    tenant: tenant,
    realm: realm,
    device: device1
  } do
    device2 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)

    public_key = public_key_fixture(tenant: tenant)

    campaign =
      create_campaign!(
        tenant,
        :public_key_add,
        %{public_key_id: public_key.id},
        max_in_progress_operations: 1
      )

    parent = self()

    stub(AstartePublicKey, :set, fn _client, astarte_dev_id, _fp, _pem ->
      send(parent, {:key_sent, astarte_dev_id})
      :ok
    end)

    {pid1, ref1} = start_executor!(PublicKeyAdd.Executor, tenant, campaign)
    assert_receive {:key_sent, first_astarte_id}, 1000

    first_device = if first_astarte_id == device1.device_id, do: device1, else: device2
    second_device = if first_device.id == device1.id, do: device2, else: device1

    assert wait_for_in_progress_target(pid1, tenant, campaign.id, first_device.id).status ==
             :in_progress

    # Pause while first device is in progress
    in_progress = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    {:ok, _pausing} = Campaigns.pause_campaign(in_progress)

    # Complete the in-progress device; executor should transition to :paused and exit
    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(first_device.id, public_key.fingerprint),
      {:public_key_status_updated, %{device_id: first_device.id, status: :present}}
    )

    assert_receive {:DOWN, ^ref1, :process, ^pid1, :normal}, 1000

    paused = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert paused.status == :paused
    refute_receive {:key_sent, _}, 50

    # Resume and finish second device
    {:ok, resumed} = Campaigns.resume_campaign(paused)
    {pid2, ref2} = start_executor!(PublicKeyAdd.Executor, tenant, resumed)

    expected_second_astarte_id = second_device.device_id
    assert_receive {:key_sent, ^expected_second_astarte_id}, 1000

    assert wait_for_in_progress_target(pid2, tenant, campaign.id, second_device.id).status ==
             :in_progress

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(second_device.id, public_key.fingerprint),
      {:public_key_status_updated, %{device_id: second_device.id, status: :present}}
    )

    assert_receive {:DOWN, ^ref2, :process, ^pid2, :normal}, 1000

    finished = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert finished.status == :finished
    assert finished.outcome == :success
  end

  test "PublicKeyAdd.Executor completes without waiting when remaining idle device disconnects",
       %{
         tenant: tenant,
         realm: realm,
         device: device1
       } do
    device2 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
    public_key = public_key_fixture(tenant: tenant)

    campaign =
      create_campaign!(
        tenant,
        :public_key_add,
        %{public_key_id: public_key.id},
        max_in_progress_operations: 1
      )

    parent = self()

    stub(AstartePublicKey, :set, fn _client, astarte_dev_id, _fp, _der ->
      send(parent, {:key_sent, astarte_dev_id})
      :ok
    end)

    {pid, ref} = start_executor!(PublicKeyAdd.Executor, tenant, campaign)
    assert_receive {:key_sent, first_astarte_id}, 1000

    first_device = if first_astarte_id == device1.device_id, do: device1, else: device2
    second_device = if first_device.id == device1.id, do: device2, else: device1

    assert wait_for_in_progress_target(pid, tenant, campaign.id, first_device.id).status ==
             :in_progress

    Ash.Seed.update!(second_device, %{online: false}, tenant: tenant)

    Phoenix.PubSub.broadcast(
      Edgehog.PubSub,
      AvailablePublicKeys.topic(first_device.id, public_key.fingerprint),
      {:public_key_status_updated, %{device_id: first_device.id, status: :present}}
    )

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1000

    finished = Campaigns.fetch_campaign!(campaign.id, tenant: tenant)
    assert finished.status == :finished
    assert finished.outcome == :success

    second_target =
      Campaigns.fetch_target_by_device_and_campaign!(second_device.id, campaign.id,
        tenant: tenant
      )

    assert second_target.status == :idle
  end
end
