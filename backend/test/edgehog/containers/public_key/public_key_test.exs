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

defmodule Edgehog.Containers.PublicKeyTest do
  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.TenantsFixtures
  import Ecto.Query

  alias Edgehog.Containers
  alias Edgehog.Containers.PublicKey
  alias Edgehog.Repo

  setup do
    %{tenant: tenant_fixture()}
  end

  describe "PublicKey" do
    test "creates a public key and derives its fingerprint from the X.509 PEM", %{tenant: tenant} do
      pem = x509_certificate_pem_fixture()
      {:ok, expected_fingerprint} = PublicKey.Fingerprint.from_pem(pem)

      assert {:ok, public_key} =
               Ash.create(
                 PublicKey,
                 %{label: "signing-cert-1", pem: pem},
                 tenant: tenant
               )

      assert public_key.label == "signing-cert-1"
      assert public_key.pem == String.trim(pem)
      assert public_key.fingerprint == expected_fingerprint
    end

    test "rejects invalid PEM certificates", %{tenant: tenant} do
      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(
                 PublicKey,
                 %{label: "invalid-cert", pem: "not-a-cert"},
                 tenant: tenant
               )

      assert Enum.any?(errors, &(&1.field == :pem))
    end

    test "rejects creating a cloud public key without PEM", %{tenant: tenant} do
      for attrs <- [%{label: "missing-pem"}, %{label: "nil-pem", pem: nil}] do
        assert {:error, %Ash.Error.Invalid{errors: errors}} =
                 Ash.create(PublicKey, attrs, tenant: tenant)

        assert [%{field: :pem}] = errors
      end
    end

    test "enforces unique label and fingerprint within a tenant", %{tenant: tenant} do
      pem = x509_certificate_pem_fixture()
      _existing = public_key_fixture(tenant: tenant, label: "shared-label", pem: pem)

      assert {:error, %Ash.Error.Invalid{}} =
               Ash.create(
                 PublicKey,
                 %{label: "shared-label", pem: x509_certificate_pem_fixture()},
                 tenant: tenant
               )

      assert {:error, %Ash.Error.Invalid{}} =
               Ash.create(
                 PublicKey,
                 %{label: "another-label", pem: pem},
                 tenant: tenant
               )
    end

    test "allows multiple tenants to define the same certificate and label", %{tenant: tenant_a} do
      tenant_b = tenant_fixture()
      pem = x509_certificate_pem_fixture()

      key_a = public_key_fixture(tenant: tenant_a, label: "vendor-key", pem: pem)
      key_b = public_key_fixture(tenant: tenant_b, label: "vendor-key", pem: pem)

      assert key_a.fingerprint == key_b.fingerprint
      assert key_a.id != key_b.id
    end

    test "updates label while keeping pem and fingerprint immutable", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant, label: "initial-label")
      other_key = public_key_fixture(tenant: tenant, label: "taken-label")

      assert {:ok, updated} =
               Containers.update_public_key(public_key, %{label: "renamed-label"}, tenant: tenant)

      assert updated.label == "renamed-label"
      assert updated.pem == public_key.pem
      assert updated.fingerprint == public_key.fingerprint

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_public_key(updated, %{label: other_key.label}, tenant: tenant)

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_public_key(
                 updated,
                 %{pem: x509_certificate_pem_fixture()},
                 tenant: tenant
               )
    end

    test "allows creating and updating public keys without a label", %{tenant: tenant} do
      pem1 = x509_certificate_pem_fixture()
      pem2 = x509_certificate_pem_fixture()

      assert {:ok, key1} = Ash.create(PublicKey, %{pem: pem1}, tenant: tenant)
      assert is_nil(key1.label)

      assert {:ok, key2} = Ash.create(PublicKey, %{label: nil, pem: pem2}, tenant: tenant)
      assert is_nil(key2.label)

      assert {:ok, labeled} =
               Containers.update_public_key(key1, %{label: "temp-label"}, tenant: tenant)

      assert {:ok, cleared} = Containers.update_public_key(labeled, %{label: nil}, tenant: tenant)
      assert is_nil(cleared.label)
    end

    test "register_device_public_key creates a PEM-less key idempotently without overwriting cloud keys",
         %{tenant: tenant} do
      fingerprint = String.duplicate("a", 64)

      assert {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)
      assert stub.fingerprint == fingerprint
      assert is_nil(stub.label)
      assert is_nil(stub.pem)

      # Repeat registration returns the same record cleanly
      assert {:ok, same_stub} =
               Containers.register_device_public_key(fingerprint, tenant: tenant)

      assert same_stub.id == stub.id

      # Existing cloud key is untouched by device registration
      cloud_key = public_key_fixture(tenant: tenant, label: "cloud-key")

      assert {:ok, unchanged} =
               Containers.register_device_public_key(cloud_key.fingerprint, tenant: tenant)

      assert unchanged.id == cloud_key.id
      assert unchanged.label == "cloud-key"
      assert unchanged.pem == cloud_key.pem
    end

    test "upgrades a device-reported stub in place on cloud create while rejecting duplicates with PEM",
         %{tenant: tenant} do
      pem = x509_certificate_pem_fixture()
      {:ok, fingerprint} = PublicKey.Fingerprint.from_pem(pem)

      {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)

      policy =
        image_policy_fixture(tenant: tenant, type: :signed_by, public_key_id: stub.id)

      assert {:ok, upgraded} =
               Ash.create(PublicKey, %{label: "promoted-key", pem: pem}, tenant: tenant)

      assert upgraded.id == stub.id
      assert upgraded.label == "promoted-key"
      assert upgraded.pem == String.trim(pem)
      assert upgraded.fingerprint == fingerprint

      reloaded_policy = Ash.get!(Edgehog.Containers.ImagePolicy, policy.id, tenant: tenant)
      assert reloaded_policy.public_key_id == stub.id

      # Second cloud create once PEM is present is rejected with fingerprint error
      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(PublicKey, %{label: "duplicate-key", pem: pem}, tenant: tenant)

      assert Enum.any?(errors, &(&1.field == :fingerprint))
    end

    test "rejects upgrading a device-reported stub when in_deletion is true", %{tenant: tenant} do
      pem = x509_certificate_pem_fixture()
      {:ok, fingerprint} = PublicKey.Fingerprint.from_pem(pem)
      {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)

      query = from(p in PublicKey, where: p.id == ^stub.id and p.tenant_id == ^tenant.tenant_id)
      Repo.update_all(query, set: [in_deletion: true])

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(PublicKey, %{label: "blocked-upgrade", pem: pem}, tenant: tenant)

      assert Enum.any?(
               errors,
               &(&1.field == :fingerprint and &1.message == "has already been taken")
             )
    end

    test "tracks user_defined across create, device registration, upsert, and user_defined read",
         %{tenant: tenant} do
      pem = x509_certificate_pem_fixture()
      {:ok, stub_fp} = PublicKey.Fingerprint.from_pem(pem)

      user_key = public_key_fixture(tenant: tenant, label: "user-key")
      assert user_key.user_defined == true

      deleting_key = public_key_fixture(tenant: tenant, label: "deleting-key")
      Ash.Seed.update!(deleting_key, %{in_deletion: true}, tenant: tenant)

      assert {:ok, stub} = Containers.register_device_public_key(stub_fp, tenant: tenant)
      assert stub.user_defined == false

      assert {:ok, listed} = Containers.list_user_defined_public_keys(tenant: tenant)
      assert Enum.map(listed, & &1.id) == [user_key.id]

      # Upserting a device-reported stub through :create promotes user_defined to true
      assert {:ok, promoted} =
               Ash.create(PublicKey, %{label: "promoted", pem: pem}, tenant: tenant)

      assert promoted.id == stub.id
      assert promoted.user_defined == true

      # Device re-reporting an existing user-defined key keeps user_defined true
      assert {:ok, re_reported} =
               Containers.register_device_public_key(user_key.fingerprint, tenant: tenant)

      assert re_reported.user_defined == true

      assert {:ok, listed_after_upsert} =
               Containers.list_user_defined_public_keys(tenant: tenant)

      assert MapSet.new(listed_after_upsert, & &1.id) == MapSet.new([user_key.id, promoted.id])
    end
  end
end
