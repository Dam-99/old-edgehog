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

defmodule Edgehog.Containers.ImagePolicyTest do
  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers
  alias Edgehog.Containers.ImagePolicy

  setup do
    %{tenant: tenant_fixture()}
  end

  describe "ImagePolicy" do
    test "creates a reject policy and derives registry_id from repository", %{tenant: tenant} do
      assert {:ok, policy} =
               Ash.create(
                 ImagePolicy,
                 %{repository: "docker.io", type: :reject},
                 tenant: tenant
               )

      assert policy.repository == "docker.io"
      assert policy.registry_id == expected_registry_id("docker.io")
      assert policy.type == :reject
      assert is_nil(policy.public_key_id)
    end

    test "creates a signed_by policy referencing a public key", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)

      assert {:ok, policy} =
               Ash.create(
                 ImagePolicy,
                 %{
                   repository: "registry.example.com:5000/team/app",
                   type: :signed_by,
                   public_key_id: public_key.id
                 },
                 tenant: tenant
               )

      assert policy.repository == "registry.example.com:5000/team/app"
      assert policy.registry_id == expected_registry_id("registry.example.com:5000/team/app")
      assert policy.type == :signed_by
      assert policy.public_key_id == public_key.id

      loaded = Ash.load!(policy, [:public_key], tenant: tenant)
      assert loaded.public_key.id == public_key.id
    end

    test "requires public_key_id when type is signed_by", %{tenant: tenant} do
      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(
                 ImagePolicy,
                 %{repository: "quay.io/my-org", type: :signed_by},
                 tenant: tenant
               )

      assert Enum.any?(errors, fn
               %{field: :public_key_id} -> true
               %{fields: fields} -> :public_key_id in fields
               _ -> false
             end)
    end

    test "forbids public_key_id when type is reject", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(
                 ImagePolicy,
                 %{
                   repository: "quay.io/my-org",
                   type: :reject,
                   public_key_id: public_key.id
                 },
                 tenant: tenant
               )

      assert Enum.any?(errors, fn
               %{field: :public_key_id} -> true
               %{fields: fields} -> :public_key_id in fields
               _ -> false
             end)
    end

    test "validates repository scope formats", %{tenant: tenant} do
      for valid_repo <- [
            "docker.io",
            "quay.io/my-org",
            "registry.example.com:5000/team/app",
            "127.0.0.1:5000/my_repo/sub.app",
            "[::1]:5000/team",
            "[2001:db8::1]"
          ] do
        assert {:ok, _policy} =
                 Ash.create(
                   ImagePolicy,
                   %{repository: valid_repo, type: :reject},
                   tenant: tenant
                 )
      end

      for invalid_repo <- [
            "",
            "/docker.io",
            "docker.io/",
            "docker.io//library",
            "docker.io/Library",
            "docker.io/library/nginx:latest",
            "docker.io/library/nginx@sha256:abcdef",
            "docker.io:0/library",
            "docker.io:0080/library",
            "docker.io:+5000/library",
            "docker.io:70000/library",
            "[127.0.0.1]/library",
            "[127.0.0.1]:5000/library",
            "010.0.0.1/library",
            "127.0.0.9999/library",
            "12345/library",
            "not a host/repo"
          ] do
        assert {:error, %Ash.Error.Invalid{}} =
                 Ash.create(
                   ImagePolicy,
                   %{repository: invalid_repo, type: :reject},
                   tenant: tenant
                 )
      end

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Ash.create(
                 ImagePolicy,
                 %{repository: nil, type: :reject},
                 tenant: tenant
               )

      repository_errors = Enum.filter(errors, &(&1.field == :repository))
      assert length(repository_errors) == 1
    end

    test "rejects creating a signed_by policy referencing another tenant's public key", %{
      tenant: tenant_a
    } do
      tenant_b = tenant_fixture()
      other_public_key = public_key_fixture(tenant: tenant_b)

      assert {:error, %Ash.Error.Invalid{}} =
               Ash.create(
                 ImagePolicy,
                 %{
                   repository: "quay.io/cross-tenant",
                   type: :signed_by,
                   public_key_id: other_public_key.id
                 },
                 tenant: tenant_a
               )
    end

    test "enforces unique repository within a tenant but allows same repository across tenants",
         %{
           tenant: tenant_a
         } do
      tenant_b = tenant_fixture()

      policy_a = image_policy_fixture(tenant: tenant_a, repository: "docker.io", type: :reject)

      assert {:error, %Ash.Error.Invalid{}} =
               Ash.create(
                 ImagePolicy,
                 %{repository: "docker.io", type: :reject},
                 tenant: tenant_a
               )

      policy_b = image_policy_fixture(tenant: tenant_b, repository: "docker.io", type: :reject)
      assert policy_a.registry_id == policy_b.registry_id
      assert policy_a.id != policy_b.id
    end

    test "prevents deleting a public key referenced by an image policy", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant)

      _policy =
        image_policy_fixture(
          tenant: tenant,
          type: :signed_by,
          public_key_id: public_key.id
        )

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.destroy_public_key(public_key, tenant: tenant)
    end

    test "allows deleting a tenant that owns a public key referenced by a signed_by policy" do
      ephemeral_tenant = tenant_fixture()
      public_key = public_key_fixture(tenant: ephemeral_tenant)

      _policy =
        image_policy_fixture(
          tenant: ephemeral_tenant,
          type: :signed_by,
          public_key_id: public_key.id
        )

      assert :ok = Ash.destroy(ephemeral_tenant, action: :destroy)
    end

    test "updates policy between :reject and :signed_by and swaps public keys", %{tenant: tenant} do
      key_a = public_key_fixture(tenant: tenant)
      key_b = public_key_fixture(tenant: tenant)
      policy = image_policy_fixture(tenant: tenant, repository: "quay.io/org", type: :reject)

      # :reject -> :signed_by requires public_key_id
      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_image_policy(policy, %{type: :signed_by}, tenant: tenant)

      # :reject -> :signed_by with key_a
      assert {:ok, signed_a} =
               Containers.update_image_policy(
                 policy,
                 %{type: :signed_by, public_key_id: key_a.id},
                 tenant: tenant
               )

      assert signed_a.type == :signed_by
      assert signed_a.public_key_id == key_a.id
      assert signed_a.repository == "quay.io/org"
      assert signed_a.registry_id == policy.registry_id

      # :signed_by (key_a) -> :signed_by (key_b)
      assert {:ok, signed_b} =
               Containers.update_image_policy(
                 signed_a,
                 %{type: :signed_by, public_key_id: key_b.id},
                 tenant: tenant
               )

      assert signed_b.type == :signed_by
      assert signed_b.public_key_id == key_b.id

      # :signed_by -> :reject with public_key_id is rejected
      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_image_policy(
                 signed_b,
                 %{type: :reject, public_key_id: key_b.id},
                 tenant: tenant
               )

      # :signed_by -> :reject clears public_key_id so key_b can now be deleted
      assert {:ok, rejected} =
               Containers.update_image_policy(signed_b, %{type: :reject}, tenant: tenant)

      assert rejected.type == :reject
      assert is_nil(rejected.public_key_id)
      assert :ok = Containers.destroy_public_key(key_b, tenant: tenant)
    end

    test "keeps repository immutable on update and rejects cross-tenant public keys", %{
      tenant: tenant_a
    } do
      tenant_b = tenant_fixture()
      other_key = public_key_fixture(tenant: tenant_b)
      policy = image_policy_fixture(tenant: tenant_a, repository: "docker.io/app", type: :reject)

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_image_policy(
                 policy,
                 %{repository: "docker.io/other"},
                 tenant: tenant_a
               )

      assert {:error, %Ash.Error.Invalid{}} =
               Containers.update_image_policy(
                 policy,
                 %{type: :signed_by, public_key_id: other_key.id},
                 tenant: tenant_a
               )
    end

    test "sets user_defined on create and filters list_user_defined_image_policies", %{
      tenant: tenant
    } do
      active_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/active", type: :reject)

      assert active_policy.user_defined == true

      deleting_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/deleting", type: :reject)

      Ash.Seed.update!(deleting_policy, %{in_deletion: true}, tenant: tenant)

      non_user_policy =
        image_policy_fixture(tenant: tenant, repository: "docker.io/device", type: :reject)

      Ash.Seed.update!(non_user_policy, %{user_defined: false}, tenant: tenant)

      assert {:ok, listed} = Containers.list_user_defined_image_policies(tenant: tenant)
      assert Enum.map(listed, & &1.id) == [active_policy.id]
    end
  end

  defp expected_registry_id(repository) do
    :sha256
    |> :crypto.hash(repository)
    |> Base.encode16(case: :lower)
  end
end
