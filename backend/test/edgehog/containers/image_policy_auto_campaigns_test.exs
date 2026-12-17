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

defmodule Edgehog.Containers.ImagePolicyAutoCampaignsTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Campaigns
  alias Edgehog.Campaigns.Campaign
  alias Edgehog.Campaigns.CampaignMechanism.Core
  alias Edgehog.Containers
  alias Edgehog.Containers.ImagePolicy
  alias Edgehog.Containers.PublicKey

  setup do
    tenant = tenant_fixture()
    realm = realm_fixture(tenant: tenant)
    %{tenant: tenant, realm: realm}
  end

  defp list_campaigns(tenant) do
    Campaign
    |> Ash.read!(tenant: tenant)
    |> Ash.load!(:campaign_targets, tenant: tenant)
  end

  defp finish_all_active_campaigns!(tenant) do
    for campaign <- list_campaigns(tenant),
        campaign.status in [:scheduled, :idle, :in_progress, :pausing, :paused] do
      Campaigns.mark_campaign_successful!(campaign, tenant: tenant)
    end
  end

  describe "PublicKey auto-campaigns and in_deletion lifecycle" do
    test "create starts a fleet-wide :public_key_add campaign targeting only online devices", %{
      tenant: tenant,
      realm: realm
    } do
      device1 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      device2 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      _offline_device = device_fixture(realm_id: realm.id, online: false, tenant: tenant)

      public_key = public_key_fixture(tenant: tenant)

      assert [campaign] = list_campaigns(tenant)
      assert campaign.name == "Provision public key #{public_key.fingerprint}"
      assert is_nil(campaign.channel_id)
      assert campaign.status == :idle
      assert campaign.campaign_mechanism.type == :public_key_add
      assert campaign.campaign_mechanism.value.public_key_id == public_key.id

      target_device_ids =
        campaign.campaign_targets |> Enum.map(& &1.device_id) |> MapSet.new()

      assert target_device_ids == MapSet.new([device1.id, device2.id])
    end

    test "update is blocked while active campaign exists, succeeds once finished without spawning a campaign",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)

      assert {:error, error} =
               Containers.update_public_key(public_key, %{label: "blocked-rename"},
                 tenant: tenant
               )

      assert Exception.message(error) =~ "active campaign"

      finish_all_active_campaigns!(tenant)

      assert {:ok, updated} =
               Containers.update_public_key(public_key, %{label: "allowed-rename"},
                 tenant: tenant
               )

      assert updated.label == "allowed-rename"
      # Still only the original add campaign; label update spawns no campaign
      assert length(list_campaigns(tenant)) == 1
    end

    test "delete with 0 devices spawns finished unset campaign and destroys key immediately", %{
      tenant: tenant
    } do
      public_key = public_key_fixture(tenant: tenant)

      # With 0 devices, the auto add campaign finished immediately
      assert [add_campaign] = list_campaigns(tenant)
      assert add_campaign.status == :finished

      assert {:ok, deleted} = Containers.delete_public_key(public_key, tenant: tenant)
      assert deleted.in_deletion == true
      assert {:error, _} = Containers.fetch_public_key(public_key.id, tenant: tenant)

      campaigns = list_campaigns(tenant)
      assert Enum.any?(campaigns, &(&1.campaign_mechanism.type == :public_key_unset))
    end

    test "delete with only offline devices spawns finished unset campaign and destroys key immediately",
         %{tenant: tenant, realm: realm} do
      _offline_device = device_fixture(realm_id: realm.id, online: false, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)

      assert [add_campaign] = list_campaigns(tenant)
      assert add_campaign.status == :finished
      assert add_campaign.outcome == :success
      assert add_campaign.campaign_targets == []

      assert {:ok, deleted} = Containers.delete_public_key(public_key, tenant: tenant)
      assert deleted.in_deletion == true
      assert {:error, _} = Containers.fetch_public_key(public_key.id, tenant: tenant)

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :public_key_unset))

      assert unset_campaign.status == :finished
      assert unset_campaign.outcome == :success
      assert unset_campaign.campaign_targets == []
    end

    test "delete with devices marks in_deletion, spawns unset campaign, blocks update/delete/reference, and destroys on campaign completion",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)

      # Blocked while add campaign is active
      assert {:error, error} = Containers.delete_public_key(public_key, tenant: tenant)
      assert Exception.message(error) =~ "active campaign"

      finish_all_active_campaigns!(tenant)

      # Delete starts fleet-wide unset campaign and marks in_deletion: true
      assert {:ok, deleting} = Containers.delete_public_key(public_key, tenant: tenant)
      assert deleting.in_deletion == true

      # Still present in DB while unset campaign runs
      assert {:ok, persisted} = Containers.fetch_public_key(public_key.id, tenant: tenant)
      assert persisted.in_deletion == true

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :public_key_unset))

      assert unset_campaign
      assert unset_campaign.name == "Remove public key #{public_key.fingerprint}"
      assert is_nil(unset_campaign.channel_id)
      assert unset_campaign.status == :idle

      # Cannot create a :signed_by ImagePolicy referencing an in_deletion PublicKey
      assert {:error, ref_err} =
               ImagePolicy
               |> Ash.Changeset.for_create(
                 :create,
                 %{
                   repository: "docker.io/blocked",
                   type: :signed_by,
                   public_key_id: public_key.id
                 },
                 tenant: tenant
               )
               |> Ash.create()

      assert Exception.message(ref_err) =~ "in deletion"

      # Cannot update or delete again while unset campaign is active
      assert {:error, _} =
               Containers.update_public_key(persisted, %{label: "nope"}, tenant: tenant)

      assert {:error, _} = Containers.delete_public_key(persisted, tenant: tenant)

      # Complete unset campaign -> Core.mark_campaign_as_successful! destroys the PublicKey
      loaded_mechanism =
        Core.get_mechanism(unset_campaign.campaign_mechanism.value, unset_campaign)

      Core.mark_campaign_as_successful!(loaded_mechanism, unset_campaign)

      assert {:error, _} = Containers.fetch_public_key(public_key.id, tenant: tenant)
    end

    test "delete can be retried after a failed unset campaign, while update remains blocked on in_deletion",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)
      finish_all_active_campaigns!(tenant)

      assert {:ok, deleting} = Containers.delete_public_key(public_key, tenant: tenant)

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :public_key_unset))

      Campaigns.mark_campaign_failed!(unset_campaign, tenant: tenant)

      # Still in DB with in_deletion: true
      persisted = Containers.fetch_public_key!(deleting.id, tenant: tenant)
      assert persisted.in_deletion == true

      # Update is still blocked because in_deletion is true
      assert {:error, err} =
               Containers.update_public_key(persisted, %{label: "still-blocked"}, tenant: tenant)

      assert Exception.message(err) =~ "in deletion"

      # Retrying delete succeeds and spawns a fresh unset campaign
      assert {:ok, _} = Containers.delete_public_key(persisted, tenant: tenant)

      unset_campaigns =
        tenant
        |> list_campaigns()
        |> Enum.filter(&(&1.campaign_mechanism.type == :public_key_unset))

      assert length(unset_campaigns) == 2
    end

    test "delete is blocked while any ImagePolicy references the PublicKey", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)

      _policy =
        image_policy_fixture(tenant: tenant, type: :signed_by, public_key_id: public_key.id)

      assert {:error, error} = Containers.delete_public_key(public_key, tenant: tenant)
      assert Exception.message(error) =~ "referenced by image policies"
    end

    test "device registration starts no campaign, upgrading a stub starts :public_key_add, and deleting a PEM-less stub starts :public_key_unset",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)

      pem = x509_certificate_pem_fixture()
      {:ok, fingerprint} = PublicKey.Fingerprint.from_pem(pem)
      {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)

      assert [] == list_campaigns(tenant)

      assert {:ok, upgraded} =
               Ash.create(PublicKey, %{pem: pem}, tenant: tenant)

      assert upgraded.id == stub.id

      assert [add_campaign] = list_campaigns(tenant)
      assert add_campaign.name == "Provision public key #{fingerprint}"
      assert add_campaign.campaign_mechanism.type == :public_key_add
      assert add_campaign.campaign_mechanism.value.public_key_id == stub.id

      # Deleting a separate PEM-less stub starts :public_key_unset using its fingerprint
      other_fp = String.duplicate("e", 64)
      {:ok, other_stub} = Containers.register_device_public_key(other_fp, tenant: tenant)

      assert {:ok, deleting} = Containers.delete_public_key(other_stub, tenant: tenant)
      assert deleting.in_deletion == true

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :public_key_unset))

      assert unset_campaign
      assert unset_campaign.name == "Remove public key #{other_fp}"
      assert unset_campaign.campaign_mechanism.value.public_key_id == other_stub.id
    end
  end

  describe "ImagePolicy auto-campaigns and in_deletion lifecycle" do
    test "create and update spawn fleet-wide add and update campaigns with active-campaign guards",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)
      finish_all_active_campaigns!(tenant)

      policy = image_policy_fixture(tenant: tenant, type: :reject)

      add_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :image_policy_add))

      assert add_campaign
      assert is_nil(add_campaign.channel_id)
      assert add_campaign.campaign_mechanism.value.image_policy_id == policy.id

      # Update and delete are blocked while add campaign is active
      assert {:error, err1} =
               Containers.update_image_policy(
                 policy,
                 %{type: :signed_by, public_key_id: public_key.id},
                 tenant: tenant
               )

      assert Exception.message(err1) =~ "active campaign"

      assert {:error, err2} = Containers.delete_image_policy(policy, tenant: tenant)
      assert Exception.message(err2) =~ "active campaign"

      # Finish add campaign -> update succeeds and spawns :image_policy_update campaign
      finish_all_active_campaigns!(tenant)

      assert {:ok, updated} =
               Containers.update_image_policy(
                 policy,
                 %{type: :signed_by, public_key_id: public_key.id},
                 tenant: tenant
               )

      assert updated.type == :signed_by

      update_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :image_policy_update))

      assert update_campaign
      assert is_nil(update_campaign.channel_id)
      assert update_campaign.campaign_mechanism.value.image_policy_id == policy.id
    end

    test "update rejects referencing a PublicKey marked in_deletion", %{
      tenant: tenant,
      realm: realm
    } do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      pk_deleting = public_key_fixture(tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)
      finish_all_active_campaigns!(tenant)

      assert {:ok, _} = Containers.delete_public_key(pk_deleting, tenant: tenant)

      assert {:error, err} =
               Containers.update_image_policy(
                 policy,
                 %{type: :signed_by, public_key_id: pk_deleting.id},
                 tenant: tenant
               )

      assert Exception.message(err) =~ "in deletion"
    end

    test "delete marks in_deletion, spawns unset campaign, and destroys policy on completion", %{
      tenant: tenant,
      realm: realm
    } do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)
      finish_all_active_campaigns!(tenant)

      assert {:ok, deleting} = Containers.delete_image_policy(policy, tenant: tenant)
      assert deleting.in_deletion == true
      assert {:ok, persisted} = Containers.fetch_image_policy(policy.id, tenant: tenant)
      assert persisted.in_deletion == true

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :image_policy_unset))

      assert unset_campaign
      assert is_nil(unset_campaign.channel_id)

      loaded_mechanism =
        Core.get_mechanism(unset_campaign.campaign_mechanism.value, unset_campaign)

      Core.mark_campaign_as_successful!(loaded_mechanism, unset_campaign)

      assert {:error, _} = Containers.fetch_image_policy(policy.id, tenant: tenant)
    end

    test "delete with 0 devices immediately destroys the ImagePolicy", %{tenant: tenant} do
      policy = image_policy_fixture(tenant: tenant, type: :reject)

      assert {:ok, deleted} = Containers.delete_image_policy(policy, tenant: tenant)
      assert deleted.in_deletion == true
      assert {:error, _} = Containers.fetch_image_policy(policy.id, tenant: tenant)
    end

    test "create and delete with only offline devices finish immediately and destroy the ImagePolicy",
         %{tenant: tenant, realm: realm} do
      _offline_device = device_fixture(realm_id: realm.id, online: false, tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)

      assert [add_campaign] = list_campaigns(tenant)
      assert add_campaign.status == :finished
      assert add_campaign.outcome == :success
      assert add_campaign.campaign_targets == []

      assert {:ok, deleted} = Containers.delete_image_policy(policy, tenant: tenant)
      assert deleted.in_deletion == true
      assert {:error, _} = Containers.fetch_image_policy(policy.id, tenant: tenant)

      unset_campaign =
        tenant
        |> list_campaigns()
        |> Enum.find(&(&1.campaign_mechanism.type == :image_policy_unset))

      assert unset_campaign.status == :finished
      assert unset_campaign.outcome == :success
      assert unset_campaign.campaign_targets == []
    end
  end

  describe "GraphQL deletePublicKey and deleteImagePolicy with active fleet" do
    test "GraphQL delete mutations return inDeletion: true while unset campaign runs", %{
      tenant: tenant,
      realm: realm
    } do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)
      finish_all_active_campaigns!(tenant)

      pk_gid = AshGraphql.Resource.encode_relay_id(public_key)
      policy_gid = AshGraphql.Resource.encode_relay_id(policy)

      pk_doc = """
      mutation DeletePublicKey($id: ID!) {
        deletePublicKey(id: $id) {
          result {
            id
            inDeletion
          }
        }
      }
      """

      pk_result =
        Absinthe.run!(pk_doc, EdgehogWeb.Schema,
          variables: %{"id" => pk_gid},
          context: %{tenant: tenant, actor: %{}}
        )

      assert %{
               data: %{
                 "deletePublicKey" => %{"result" => %{"id" => ^pk_gid, "inDeletion" => true}}
               }
             } =
               pk_result

      policy_doc = """
      mutation DeleteImagePolicy($id: ID!) {
        deleteImagePolicy(id: $id) {
          result {
            id
            inDeletion
          }
        }
      }
      """

      policy_result =
        Absinthe.run!(policy_doc, EdgehogWeb.Schema,
          variables: %{"id" => policy_gid},
          context: %{tenant: tenant, actor: %{}}
        )

      assert %{
               data: %{
                 "deleteImagePolicy" => %{
                   "result" => %{"id" => ^policy_gid, "inDeletion" => true}
                 }
               }
             } = policy_result
    end

    test "hasActiveCampaign aggregate reflects active vs finished campaigns in batch queries",
         %{
           tenant: tenant,
           realm: realm
         } do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      pk_finished = public_key_fixture(tenant: tenant)
      policy_finished = image_policy_fixture(tenant: tenant, type: :reject)
      finish_all_active_campaigns!(tenant)

      pk_active = public_key_fixture(tenant: tenant)
      policy_active = image_policy_fixture(tenant: tenant, type: :reject)

      query = """
      query {
        publicKeys {
          edges {
            node {
              id
              hasActiveCampaign
            }
          }
        }
        imagePolicies {
          edges {
            node {
              id
              hasActiveCampaign
            }
          }
        }
      }
      """

      result = Absinthe.run!(query, EdgehogWeb.Schema, context: %{tenant: tenant, actor: %{}})
      refute Map.get(result, :errors)

      pk_by_id =
        Map.new(result.data["publicKeys"]["edges"], fn %{"node" => n} ->
          {n["id"], n["hasActiveCampaign"]}
        end)

      policy_by_id =
        Map.new(result.data["imagePolicies"]["edges"], fn %{"node" => n} ->
          {n["id"], n["hasActiveCampaign"]}
        end)

      assert pk_by_id[AshGraphql.Resource.encode_relay_id(pk_finished)] == false
      assert pk_by_id[AshGraphql.Resource.encode_relay_id(pk_active)] == true
      assert policy_by_id[AshGraphql.Resource.encode_relay_id(policy_finished)] == false
      assert policy_by_id[AshGraphql.Resource.encode_relay_id(policy_active)] == true
    end

    test "batch Ash.load!(:active_campaign_exists) and :has_active_campaign track idle and scheduled -> finished lifecycle",
         %{tenant: tenant, realm: realm} do
      _device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)

      pk_finished = public_key_fixture(tenant: tenant)
      pk_scheduled = public_key_fixture(tenant: tenant)
      policy_finished = image_policy_fixture(tenant: tenant, type: :reject)
      policy_scheduled = image_policy_fixture(tenant: tenant, type: :reject)
      finish_all_active_campaigns!(tenant)

      pk_idle = public_key_fixture(tenant: tenant)
      policy_idle = image_policy_fixture(tenant: tenant, type: :reject)

      future = DateTime.add(DateTime.utc_now(), 3600, :second)

      scheduled_pk_campaign =
        Campaign
        |> Ash.Changeset.for_create(
          :create,
          %{
            name: "Scheduled key unset",
            scheduled_at_timestamp: future,
            campaign_mechanism: %Ash.Union{
              type: :public_key_unset,
              value: %{
                type: :public_key_unset,
                public_key_id: pk_scheduled.id,
                max_failure_percentage: 100.0,
                max_in_progress_operations: 10
              }
            }
          },
          tenant: tenant
        )
        |> Ash.create!()

      scheduled_policy_campaign =
        Campaign
        |> Ash.Changeset.for_create(
          :create,
          %{
            name: "Scheduled policy unset",
            scheduled_at_timestamp: future,
            campaign_mechanism: %Ash.Union{
              type: :image_policy_unset,
              value: %{
                type: :image_policy_unset,
                image_policy_id: policy_scheduled.id,
                max_failure_percentage: 100.0,
                max_in_progress_operations: 10
              }
            }
          },
          tenant: tenant
        )
        |> Ash.create!()

      assert scheduled_pk_campaign.status == :scheduled
      assert scheduled_policy_campaign.status == :scheduled

      loaded_keys =
        [pk_finished, pk_scheduled, pk_idle]
        |> Ash.load!([:active_campaign_exists, :has_active_campaign], tenant: tenant)
        |> Map.new(&{&1.id, {&1.active_campaign_exists, &1.has_active_campaign}})

      loaded_policies =
        [policy_finished, policy_scheduled, policy_idle]
        |> Ash.load!([:active_campaign_exists, :has_active_campaign], tenant: tenant)
        |> Map.new(&{&1.id, {&1.active_campaign_exists, &1.has_active_campaign}})

      assert loaded_keys[pk_finished.id] == {false, false}
      assert loaded_keys[pk_scheduled.id] == {true, true}
      assert loaded_keys[pk_idle.id] == {true, true}

      assert loaded_policies[policy_finished.id] == {false, false}
      assert loaded_policies[policy_scheduled.id] == {true, true}
      assert loaded_policies[policy_idle.id] == {true, true}

      Campaigns.mark_campaign_successful!(scheduled_pk_campaign, tenant: tenant)
      Campaigns.mark_campaign_successful!(scheduled_policy_campaign, tenant: tenant)

      reloaded_keys =
        [pk_finished, pk_scheduled, pk_idle]
        |> Ash.load!([:active_campaign_exists, :has_active_campaign], tenant: tenant)
        |> Map.new(&{&1.id, {&1.active_campaign_exists, &1.has_active_campaign}})

      reloaded_policies =
        [policy_finished, policy_scheduled, policy_idle]
        |> Ash.load!([:active_campaign_exists, :has_active_campaign], tenant: tenant)
        |> Map.new(&{&1.id, {&1.active_campaign_exists, &1.has_active_campaign}})

      assert reloaded_keys[pk_finished.id] == {false, false}
      assert reloaded_keys[pk_scheduled.id] == {false, false}
      assert reloaded_keys[pk_idle.id] == {true, true}

      assert reloaded_policies[policy_finished.id] == {false, false}
      assert reloaded_policies[policy_scheduled.id] == {false, false}
      assert reloaded_policies[policy_idle.id] == {true, true}
    end
  end
end
