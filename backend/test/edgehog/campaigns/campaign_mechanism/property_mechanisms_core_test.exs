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

defmodule Edgehog.Campaigns.CampaignMechanism.PropertyMechanismsCoreTest do
  use Edgehog.DataCase, async: true

  import Edgehog.AstarteFixtures
  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.DeviceStatus
  alias Edgehog.Astarte.Device.ImagePolicy, as: AstarteImagePolicy
  alias Edgehog.Astarte.Device.ImagePolicy.RequestData
  alias Edgehog.Astarte.Device.PublicKey, as: AstartePublicKey
  alias Edgehog.Astarte.InterfaceVersion
  alias Edgehog.Audit.Event
  alias Edgehog.Campaigns
  alias Edgehog.Campaigns.Campaign
  alias Edgehog.Campaigns.CampaignMechanism.Core, as: MechanismCore
  alias Edgehog.Campaigns.CampaignMechanism.Helpers.Property
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyAdd
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyUnset
  alias Edgehog.Campaigns.CampaignMechanism.ImagePolicyUpdate
  alias Edgehog.Campaigns.CampaignMechanism.PublicKeyAdd
  alias Edgehog.Campaigns.CampaignMechanism.PublicKeyUnset
  alias Edgehog.Config
  alias Edgehog.Containers
  alias Edgehog.Error.AstarteAPIError
  alias Edgehog.Error.DeviceOffline

  setup do
    tenant = tenant_fixture()
    realm = realm_fixture(tenant: tenant)
    device = device_fixture(realm_id: realm.id, online: true, tenant: tenant)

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

  defp stub_device_introspection(introspection) do
    stub(DeviceStatus, :get, fn _client, _device_id ->
      {:ok, %DeviceStatus{introspection: introspection}}
    end)
  end

  defp create_campaign!(tenant, type, extra_attrs) do
    mechanism_attrs =
      Map.merge(
        %{
          type: type,
          max_failure_percentage: 50.0,
          max_in_progress_operations: 5,
          request_retries: 2,
          request_timeout_seconds: 60
        },
        extra_attrs
      )

    Campaign
    |> Ash.Changeset.for_create(
      :create,
      %{
        name: "test-#{type}-#{System.unique_integer([:positive])}",
        campaign_mechanism: %Ash.Union{type: type, value: mechanism_attrs}
      },
      tenant: tenant
    )
    |> Ash.create!()
  end

  describe "PublicKeyAdd and PublicKeyUnset Core" do
    test "do_operation skips devices lacking :public_keys capability", %{
      tenant: tenant,
      device: device
    } do
      public_key = public_key_fixture(tenant: tenant)
      campaign = create_campaign!(tenant, :public_key_add, %{public_key_id: public_key.id})
      mechanism = MechanismCore.get_mechanism(%PublicKeyAdd{}, campaign)

      target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, campaign.id, tenant: tenant)

      stub_device_introspection(%{})

      assert {:ok, :already_in_desired_state} = MechanismCore.do_operation(mechanism, target)
    end

    test "PublicKeyAdd do_operation and retry_operation invoke AstartePublicKey.set", %{
      tenant: tenant,
      device: device
    } do
      public_key = public_key_fixture(tenant: tenant)
      campaign = create_campaign!(tenant, :public_key_add, %{public_key_id: public_key.id})
      mechanism = MechanismCore.get_mechanism(%PublicKeyAdd{}, campaign)

      target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, campaign.id, tenant: tenant)

      stub_device_introspection(full_introspection())

      device_id = device.device_id
      fingerprint = public_key.fingerprint

      expect(AstartePublicKey, :set, 2, fn _client, ^device_id, ^fingerprint, der ->
        assert is_binary(der)
        :ok
      end)

      assert {:ok, updated_target} = MechanismCore.do_operation(mechanism, target)
      assert updated_target.status == :in_progress
      assert :ok = MechanismCore.retry_operation(mechanism, updated_target)
    end

    test "has_idle_targets?/3 only considers idle targets with online devices", %{
      tenant: tenant,
      device: device
    } do
      public_key = public_key_fixture(tenant: tenant)
      campaign = create_campaign!(tenant, :public_key_add, %{public_key_id: public_key.id})
      mechanism = MechanismCore.get_mechanism(%PublicKeyAdd{}, campaign)

      assert MechanismCore.has_idle_targets?(mechanism, tenant.tenant_id, campaign.id) == true

      Ash.Seed.update!(device, %{online: false}, tenant: tenant)

      assert MechanismCore.has_idle_targets?(mechanism, tenant.tenant_id, campaign.id) == false
    end

    test "PublicKeyUnset do_operation unsets key and mark_campaign_as_successful! destroys in_deletion key",
         %{tenant: tenant, device: device} do
      public_key = public_key_fixture(tenant: tenant)

      public_key = Ash.Seed.update!(public_key, %{in_deletion: true}, tenant: tenant)

      campaign = create_campaign!(tenant, :public_key_unset, %{public_key_id: public_key.id})
      mechanism = MechanismCore.get_mechanism(%PublicKeyUnset{}, campaign)

      target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, campaign.id, tenant: tenant)

      stub_device_introspection(full_introspection())

      device_id = device.device_id
      fingerprint = public_key.fingerprint

      expect(AstartePublicKey, :unset, fn _client, ^device_id, ^fingerprint -> :ok end)

      assert {:ok, updated_target} = MechanismCore.do_operation(mechanism, target)
      assert updated_target.status == :in_progress

      finished = MechanismCore.mark_campaign_as_successful!(mechanism, campaign)
      assert finished.status == :finished
      assert finished.outcome == :success
      assert {:error, _} = Containers.fetch_public_key(public_key.id, tenant: tenant)
    end
  end

  describe "ImagePolicyAdd, ImagePolicyUpdate, and ImagePolicyUnset Core" do
    test "do_operation skips devices lacking :image_policies capability", %{
      tenant: tenant,
      device: device
    } do
      policy = image_policy_fixture(tenant: tenant, type: :reject)
      campaign = create_campaign!(tenant, :image_policy_add, %{image_policy_id: policy.id})
      mechanism = MechanismCore.get_mechanism(%ImagePolicyAdd{}, campaign)

      target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, campaign.id, tenant: tenant)

      stub_device_introspection(%{})

      assert {:ok, :already_in_desired_state} = MechanismCore.do_operation(mechanism, target)
    end

    test "ImagePolicyAdd calls set with unset_key_id?: false and ImagePolicyUpdate passes unset_key_id?: true for :reject",
         %{tenant: tenant, device: device} do
      policy = image_policy_fixture(tenant: tenant, repository: "docker.io/app", type: :reject)
      add_campaign = create_campaign!(tenant, :image_policy_add, %{image_policy_id: policy.id})
      add_mech = MechanismCore.get_mechanism(%ImagePolicyAdd{}, add_campaign)

      add_target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, add_campaign.id, tenant: tenant)

      upd_campaign =
        create_campaign!(tenant, :image_policy_update, %{image_policy_id: policy.id})

      upd_mech = MechanismCore.get_mechanism(%ImagePolicyUpdate{}, upd_campaign)

      upd_target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, upd_campaign.id, tenant: tenant)

      stub_device_introspection(full_introspection())

      device_id = device.device_id
      registry_id = policy.registry_id

      expect(AstarteImagePolicy, :set, fn _client,
                                          ^device_id,
                                          %RequestData{registry_id: ^registry_id, type: :reject},
                                          [unset_key_id?: false] ->
        :ok
      end)

      assert {:ok, %{status: :in_progress}} = MechanismCore.do_operation(add_mech, add_target)

      expect(AstarteImagePolicy, :set, fn _client,
                                          ^device_id,
                                          %RequestData{registry_id: ^registry_id, type: :reject},
                                          [unset_key_id?: true] ->
        :ok
      end)

      assert {:ok, %{status: :in_progress}} = MechanismCore.do_operation(upd_mech, upd_target)
    end

    test "ImagePolicyUnset unsets policy and destroys in_deletion policy on fleet campaign success",
         %{tenant: tenant, device: device} do
      policy = image_policy_fixture(tenant: tenant, type: :reject)

      policy = Ash.Seed.update!(policy, %{in_deletion: true}, tenant: tenant)

      campaign = create_campaign!(tenant, :image_policy_unset, %{image_policy_id: policy.id})
      mechanism = MechanismCore.get_mechanism(%ImagePolicyUnset{}, campaign)

      target =
        Campaigns.fetch_target_by_device_and_campaign!(device.id, campaign.id, tenant: tenant)

      stub_device_introspection(full_introspection())

      device_id = device.device_id
      registry_id = policy.registry_id

      expect(AstarteImagePolicy, :unset, fn _client,
                                            ^device_id,
                                            ^registry_id,
                                            [unset_key_id?: true] ->
        :ok
      end)

      assert {:ok, %{status: :in_progress}} = MechanismCore.do_operation(mechanism, target)

      finished = MechanismCore.mark_campaign_as_successful!(mechanism, campaign)
      assert finished.status == :finished
      assert {:error, _} = Containers.fetch_image_policy(policy.id, tenant: tenant)
    end
  end

  describe "Property error classification" do
    test "classifies unwrapped and Ash-wrapped temporary vs permanent errors" do
      err_503 = %AstarteAPIError{
        status: 503,
        response: "unavailable",
        device_id: "d",
        interface: "i"
      }

      err_422 = %AstarteAPIError{status: 422, response: "invalid", device_id: "d", interface: "i"}
      err_offline = %DeviceOffline{device_id: "d", interface: "i"}

      assert Property.temporary_error?(%Ash.Error.Unknown{errors: [err_503]})
      assert Property.temporary_error?(%Ash.Error.Unknown{errors: [err_offline]})
      assert Property.temporary_error?("connection refused")
      refute Property.temporary_error?(%Ash.Error.Unknown{errors: [err_422]})

      assert Property.error_message(%Ash.Error.Unknown{errors: [err_503]}, 42) =~ "503"
      assert Property.error_message(%Ash.Error.Unknown{errors: [err_offline]}, 42) =~ "offline"
    end
  end

  describe "audit events" do
    setup do
      stub(Config, :audit_log_events?, fn -> false end)
      stub(Config, :audit_store_events?, fn -> true end)
      :ok
    end

    test "audits device operation failure and timeout events", %{tenant: tenant, device: device} do
      public_key = public_key_fixture(tenant: tenant)
      mechanism = %PublicKeyAdd{public_key_id: public_key.id, public_key: public_key}

      device_failure = %{
        device_id: device.id,
        tenant_id: tenant.tenant_id,
        status: :error,
        message: "signature verification error"
      }

      assert :ok = MechanismCore.format_operation_failure_log(mechanism, device_failure)

      timeout_op =
        MechanismCore.mark_operation_as_timed_out!(mechanism, device.id, tenant.tenant_id)

      assert :ok = MechanismCore.format_operation_failure_log(mechanism, timeout_op)

      events = Ash.read!(Event, tenant: tenant)

      assert Enum.any?(events, fn event ->
               event.log_level == :notice and
                 event.message ==
                   "Device #{device.id} public_key_add operation failed: signature verification error" and
                 event.metadata["device_id"] == device.id and
                 event.metadata["mechanism_type"] == "public_key_add" and
                 event.metadata["detail"] == "signature verification error"
             end)

      assert Enum.any?(events, fn event ->
               event.log_level == :notice and
                 event.message == "Device #{device.id} public_key_add operation failed: timed out" and
                 event.metadata["device_id"] == device.id and
                 event.metadata["mechanism_type"] == "public_key_add" and
                 event.metadata["detail"] == "timed out"
             end)
    end

    test "audits warning when post-unset cleanup destroy fails", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)

      _policy =
        image_policy_fixture(tenant: tenant, type: :signed_by, public_key_id: public_key.id)

      public_key = Ash.Seed.update!(public_key, %{in_deletion: true}, tenant: tenant)
      campaign = create_campaign!(tenant, :public_key_unset, %{public_key_id: public_key.id})
      mechanism = MechanismCore.get_mechanism(%PublicKeyUnset{}, campaign)

      assert :ok = Property.maybe_destroy_if_in_deletion(:public_key, mechanism, campaign)

      events = Ash.read!(Event, tenant: tenant)

      assert Enum.any?(events, fn event ->
               event.log_level == :warning and
                 event.message =~
                   "Could not destroy public key #{public_key.id} after unset campaign #{campaign.id}:" and
                 event.metadata["campaign_id"] == campaign.id and
                 event.metadata["resource_type"] == "public_key" and
                 event.metadata["resource_id"] == public_key.id
             end)
    end
  end
end
