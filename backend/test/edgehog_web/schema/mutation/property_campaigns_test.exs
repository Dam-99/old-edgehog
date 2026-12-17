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

defmodule EdgehogWeb.Schema.Mutation.PropertyCampaignsTest do
  use EdgehogWeb.GraphqlCase, async: false
  use Oban.Testing, repo: Edgehog.Repo

  import Edgehog.AstarteFixtures
  import Edgehog.BaseImagesFixtures
  import Edgehog.CampaignsFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.GroupsFixtures

  alias Edgehog.Campaigns.Campaign
  alias Edgehog.Campaigns.Campaign.Workers.ScheduleCampaign
  alias Edgehog.Campaigns.ExecutorRegistry
  alias Edgehog.Containers

  @create_campaign_doc """
  mutation CreateCampaign($input: CreateCampaignInput!) {
    createCampaign(input: $input) {
      result {
        id
        name
        status
        outcome
        channel {
          id
        }
        campaignTargets {
          edges {
            node {
              status
              device {
                id
              }
            }
          }
        }
        campaignMechanism {
          ... on PublicKeyAdd {
            maxFailurePercentage
            maxInProgressOperations
            publicKey {
              id
            }
          }
          ... on PublicKeyUnset {
            maxFailurePercentage
            maxInProgressOperations
            publicKey {
              id
            }
          }
          ... on ImagePolicyAdd {
            maxFailurePercentage
            maxInProgressOperations
            imagePolicy {
              id
            }
          }
          ... on ImagePolicyUpdate {
            maxFailurePercentage
            maxInProgressOperations
            imagePolicy {
              id
            }
          }
          ... on ImagePolicyUnset {
            maxFailurePercentage
            maxInProgressOperations
            imagePolicy {
              id
            }
          }
        }
      }
    }
  }
  """

  describe "createCampaign mutation for public key and image policy mechanisms" do
    test "creates fleet-wide campaigns (without channelId) for all 5 property mechanisms and starts executors",
         %{tenant: tenant} do
      realm = realm_fixture(tenant: tenant)
      device1 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      device2 = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      _offline_device = device_fixture(realm_id: realm.id, online: false, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)

      pk_gid = AshGraphql.Resource.encode_relay_id(public_key)
      policy_gid = AshGraphql.Resource.encode_relay_id(policy)

      expected_device_gids =
        MapSet.new([
          AshGraphql.Resource.encode_relay_id(device1),
          AshGraphql.Resource.encode_relay_id(device2)
        ])

      cases = [
        {"publicKeyAdd", :public_key_add, %{"publicKeyId" => pk_gid}, "publicKey", pk_gid},
        {"publicKeyUnset", :public_key_unset, %{"publicKeyId" => pk_gid}, "publicKey", pk_gid},
        {"imagePolicyAdd", :image_policy_add, %{"imagePolicyId" => policy_gid}, "imagePolicy",
         policy_gid},
        {"imagePolicyUpdate", :image_policy_update, %{"imagePolicyId" => policy_gid},
         "imagePolicy", policy_gid},
        {"imagePolicyUnset", :image_policy_unset, %{"imagePolicyId" => policy_gid}, "imagePolicy",
         policy_gid}
      ]

      for {gql_key, mechanism_type, ref_map, result_rel_key, expected_ref_gid} <- cases do
        mechanism_input =
          Map.merge(
            %{
              "maxFailurePercentage" => 10.0,
              "maxInProgressOperations" => 5,
              "requestRetries" => 2,
              "requestTimeoutSeconds" => 60
            },
            ref_map
          )

        result =
          Absinthe.run!(@create_campaign_doc, EdgehogWeb.Schema,
            variables: %{
              "input" => %{
                "name" => "Fleet #{gql_key}",
                "campaignMechanism" => %{gql_key => mechanism_input}
              }
            },
            context: %{tenant: tenant, actor: %{}}
          )

        refute Map.get(result, :errors)
        assert %{data: %{"createCampaign" => %{"result" => campaign_data}}} = result

        assert campaign_data["name"] == "Fleet #{gql_key}"
        assert campaign_data["status"] == "IDLE"
        assert is_nil(campaign_data["channel"])
        assert campaign_data["campaignMechanism"][result_rel_key]["id"] == expected_ref_gid

        target_gids =
          campaign_data["campaignTargets"]["edges"]
          |> Enum.map(& &1["node"]["device"]["id"])
          |> MapSet.new()

        assert target_gids == expected_device_gids

        assert_campaign_executor_started(tenant, campaign_data["id"], mechanism_type)
      end
    end

    test "creates channel-scoped property campaign targeting only channel devices", %{
      tenant: tenant
    } do
      realm = realm_fixture(tenant: tenant)
      group = device_group_fixture(selector: ~s("canary" in tags), tenant: tenant)
      channel = channel_fixture(target_group_ids: [group.id], tenant: tenant)

      canary_device =
        [realm_id: realm.id, online: true, tenant: tenant]
        |> device_fixture()
        |> add_tags(["canary"])

      _offline_canary_device =
        [realm_id: realm.id, online: false, tenant: tenant]
        |> device_fixture()
        |> add_tags(["canary"])

      _other_device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)
      public_key = public_key_fixture(tenant: tenant)

      channel_gid = AshGraphql.Resource.encode_relay_id(channel)
      pk_gid = AshGraphql.Resource.encode_relay_id(public_key)
      canary_gid = AshGraphql.Resource.encode_relay_id(canary_device)

      result =
        Absinthe.run!(@create_campaign_doc, EdgehogWeb.Schema,
          variables: %{
            "input" => %{
              "name" => "Canary Key Unset",
              "channelId" => channel_gid,
              "campaignMechanism" => %{
                "publicKeyUnset" => %{
                  "publicKeyId" => pk_gid,
                  "maxFailurePercentage" => 0.0,
                  "maxInProgressOperations" => 5
                }
              }
            }
          },
          context: %{tenant: tenant, actor: %{}}
        )

      refute Map.get(result, :errors)
      assert %{data: %{"createCampaign" => %{"result" => campaign_data}}} = result
      assert campaign_data["channel"]["id"] == channel_gid

      assert [%{"node" => %{"device" => %{"id" => ^canary_gid}}}] =
               campaign_data["campaignTargets"]["edges"]
    end

    test "rejects firmwareUpgrade campaign when channelId is omitted", %{tenant: tenant} do
      base_image = base_image_fixture(tenant: tenant)
      base_image_gid = AshGraphql.Resource.encode_relay_id(base_image)

      result =
        Absinthe.run!(@create_campaign_doc, EdgehogWeb.Schema,
          variables: %{
            "input" => %{
              "name" => "Missing Channel Firmware",
              "campaignMechanism" => %{
                "firmwareUpgrade" => %{
                  "baseImageId" => base_image_gid,
                  "maxFailurePercentage" => 10.0,
                  "maxInProgressOperations" => 5
                }
              }
            }
          },
          context: %{tenant: tenant, actor: %{}}
        )

      assert %{errors: [error | _]} = result
      assert error.fields == [:channel_id]
      assert error.message =~ "is required"
    end

    test "rejects publicKeyAdd campaign and allows publicKeyUnset and signedBy policy for PEM-less device key",
         %{tenant: tenant} do
      fingerprint = String.duplicate("d", 64)
      {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)
      stub_gid = AshGraphql.Resource.encode_relay_id(stub)

      add_result =
        Absinthe.run!(@create_campaign_doc, EdgehogWeb.Schema,
          variables: %{
            "input" => %{
              "name" => "Add PEM-less key",
              "campaignMechanism" => %{
                "publicKeyAdd" => %{
                  "publicKeyId" => stub_gid,
                  "maxFailurePercentage" => 10.0,
                  "maxInProgressOperations" => 5
                }
              }
            }
          },
          context: %{tenant: tenant, actor: %{}}
        )

      assert %{errors: [error | _]} = add_result
      assert error.fields == [:public_key_id]
      assert error.message =~ "cannot provision a public key without PEM certificate data"

      unset_result =
        Absinthe.run!(@create_campaign_doc, EdgehogWeb.Schema,
          variables: %{
            "input" => %{
              "name" => "Unset PEM-less key",
              "campaignMechanism" => %{
                "publicKeyUnset" => %{
                  "publicKeyId" => stub_gid,
                  "maxFailurePercentage" => 10.0,
                  "maxInProgressOperations" => 5
                }
              }
            }
          },
          context: %{tenant: tenant, actor: %{}}
        )

      refute Map.get(unset_result, :errors)

      assert %{
               data: %{
                 "createCampaign" => %{
                   "result" => %{
                     "campaignMechanism" => %{"publicKey" => %{"id" => ^stub_gid}}
                   }
                 }
               }
             } = unset_result

      policy_doc = """
      mutation CreateImagePolicy($input: CreateImagePolicyInput!) {
        createImagePolicy(input: $input) {
          result {
            id
            type
            publicKey {
              id
              fingerprint
            }
          }
        }
      }
      """

      policy_result =
        Absinthe.run!(policy_doc, EdgehogWeb.Schema,
          variables: %{
            "input" => %{
              "repository" => "docker.io/device-signed",
              "type" => "SIGNED_BY",
              "publicKeyId" => stub_gid
            }
          },
          context: %{tenant: tenant, actor: %{}}
        )

      refute Map.get(policy_result, :errors)

      assert %{
               data: %{
                 "createImagePolicy" => %{
                   "result" => %{
                     "type" => "SIGNED_BY",
                     "publicKey" => %{"id" => ^stub_gid, "fingerprint" => ^fingerprint}
                   }
                 }
               }
             } = policy_result
    end
  end

  describe "publicKeyCampaigns and imagePolicyCampaigns queries" do
    test "list only their respective campaign types", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, type: :reject)

      # Both fixtures auto-created fleet campaigns (finished immediately with 0 devices)
      query = """
      query {
        publicKeyCampaigns {
          edges {
            node {
              id
              campaignMechanism {
                __typename
              }
            }
          }
        }
        imagePolicyCampaigns {
          edges {
            node {
              id
              campaignMechanism {
                __typename
              }
            }
          }
        }
        securityCampaigns {
          edges {
            node {
              id
              campaignMechanism {
                __typename
              }
            }
          }
        }
      }
      """

      result = Absinthe.run!(query, EdgehogWeb.Schema, context: %{tenant: tenant, actor: %{}})

      refute Map.get(result, :errors)

      pk_types =
        Enum.map(
          result.data["publicKeyCampaigns"]["edges"],
          & &1["node"]["campaignMechanism"]["__typename"]
        )

      policy_types =
        Enum.map(
          result.data["imagePolicyCampaigns"]["edges"],
          & &1["node"]["campaignMechanism"]["__typename"]
        )

      security_types =
        result.data["securityCampaigns"]["edges"]
        |> Enum.map(& &1["node"]["campaignMechanism"]["__typename"])
        |> Enum.sort()

      assert pk_types == ["PublicKeyAdd"]
      assert policy_types == ["ImagePolicyAdd"]
      assert security_types == ["ImagePolicyAdd", "PublicKeyAdd"]
      assert public_key.id
      assert policy.id
    end
  end

  defp assert_campaign_executor_started(tenant, graphql_id, mechanism_type) do
    assert {:ok, %{type: :campaign, id: campaign_id}} =
             AshGraphql.Resource.decode_relay_id(graphql_id)

    campaign = Ash.get!(Campaign, campaign_id, tenant: tenant)
    job_args = %{"id" => campaign.id, "tenant" => tenant.tenant_id}

    assert_enqueued worker: ScheduleCampaign, args: job_args, queue: :campaigns
    assert {:ok, started_campaign} = perform_job(ScheduleCampaign, job_args)
    assert started_campaign.id == campaign.id

    key = {tenant.tenant_id, campaign.id, mechanism_type}
    assert [{pid, _}] = Registry.lookup(ExecutorRegistry, key)
    assert {:wait_for_start_execution, _data} = :sys.get_state(pid)
  end
end
