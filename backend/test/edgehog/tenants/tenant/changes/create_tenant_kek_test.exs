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

defmodule Edgehog.Tenants.Tenant.Changes.CreateTenantKEKTest do
  use ExUnit.Case, async: true
  use Mimic

  alias Edgehog.Secrets
  alias Edgehog.Tenants.Tenant
  alias Edgehog.Tenants.Tenant.Changes.CreateTenantKEK

  defp valid_pem_public_key do
    :secp256r1
    |> X509.PrivateKey.new_ec()
    |> X509.PublicKey.derive()
    |> X509.PublicKey.to_pem()
  end

  test "runs before_action hook and succeeds when create_tenant_kek succeeds" do
    slug = "tenant-test-123"
    public_key = valid_pem_public_key()

    expect(Secrets, :create_tenant_kek, fn ^slug -> :ok end)

    changeset =
      Tenant
      |> Ash.Changeset.for_create(:create, %{
        name: "Tenant 123",
        slug: slug,
        public_key: public_key
      })
      |> CreateTenantKEK.change([], %{})

    assert [before_action_fun | _] = changeset.before_action
    result_changeset = before_action_fun.(changeset)

    assert result_changeset.valid?
    assert result_changeset.errors == []
  end

  test "runs before_action hook and adds error when create_tenant_kek fails" do
    slug = "tenant-fail-456"
    public_key = valid_pem_public_key()

    expect(Secrets, :create_tenant_kek, fn ^slug -> :error end)

    changeset =
      Tenant
      |> Ash.Changeset.for_create(:create, %{
        name: "Tenant 456",
        slug: slug,
        public_key: public_key
      })
      |> CreateTenantKEK.change([], %{})

    assert [before_action_fun | _] = changeset.before_action
    result_changeset = before_action_fun.(changeset)

    refute result_changeset.valid?

    assert Enum.any?(result_changeset.errors, fn err ->
             err.field == :slug and String.contains?(err.message, "failed to create tenant KEK")
           end)
  end
end
