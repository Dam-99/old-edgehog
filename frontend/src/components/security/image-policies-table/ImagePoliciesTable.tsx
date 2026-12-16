/*
 * This file is part of Edgehog.
 *
 * Copyright 2026 SECO Mind Srl
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

import compact from "lodash/compact";
import { useMemo } from "react";
import { FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type {
  ImagePoliciesTable_ImagePolicyEdgeFragment$data,
  ImagePoliciesTable_ImagePolicyEdgeFragment$key,
} from "@/api/__generated__/ImagePoliciesTable_ImagePolicyEdgeFragment.graphql";

import PolicyTypeBadge from "@/components/security/policy-type-badge/PolicyTypeBadge";
import ResourceSyncBadge from "@/components/security/resource-sync-badge/ResourceSyncBadge";
import InfiniteTable from "@/components/ui/infinite-table/InfiniteTable";
import { createColumnHelper } from "@/components/ui/table/Table";
import { Link, Route } from "@/Navigation";

// We use graphql fields below in columns configuration
/* eslint-disable relay/unused-fields */
const IMAGE_POLICIES_TABLE_FRAGMENT = graphql`
  fragment ImagePoliciesTable_ImagePolicyEdgeFragment on ImagePolicyConnection {
    edges {
      node {
        id
        repository
        type
        inDeletion
        hasActiveCampaign
        publicKey {
          id
          fingerprint
        }
      }
    }
  }
`;

type TableRecord = NonNullable<
  NonNullable<ImagePoliciesTable_ImagePolicyEdgeFragment$data>["edges"]
>[number]["node"];

const columnHelper = createColumnHelper<TableRecord>();

const columns = [
  columnHelper.accessor("repository", {
    header: () => (
      <FormattedMessage
        id="components.security.image-policies-table.ImagePoliciesTable.repositoryTitle"
        defaultMessage="Repository"
      />
    ),
    meta: {
      label: "Repository",
      isPrimaryLink: true,
      getLink: (row, children) => (
        <Link
          route={Route.imagePoliciesEdit}
          params={{ imagePolicyId: row.original.id }}
          className="row-link"
          aria-label="Edit image policy"
          onClick={(e) => e.stopPropagation()}
        >
          {children}
        </Link>
      ),
    },
    cell: ({ getValue }) => getValue(),
  }),
  columnHelper.accessor("type", {
    header: () => (
      <FormattedMessage
        id="components.security.image-policies-table.ImagePoliciesTable.typeTitle"
        defaultMessage="Policy Type"
      />
    ),
    meta: {
      label: "Policy Type",
    },
    cell: ({ getValue }) => <PolicyTypeBadge type={getValue()} />,
  }),
  columnHelper.accessor("publicKey", {
    header: () => (
      <FormattedMessage
        id="components.security.image-policies-table.ImagePoliciesTable.publicKeyTitle"
        defaultMessage="Public Key"
      />
    ),
    meta: {
      label: "Public Key",
    },
    cell: ({ getValue }) => {
      const publicKey = getValue();
      if (!publicKey) {
        return <span className="text-muted">—</span>;
      }

      const value = publicKey.fingerprint;
      const truncated =
        value.length > 20 ? `${value.slice(0, 16)}…${value.slice(-8)}` : value;

      return (
        <Link
          route={Route.publicKeysEdit}
          params={{ publicKeyId: publicKey.id }}
          onClick={(e) => e.stopPropagation()}
        >
          <code title={value}>{truncated}</code>
        </Link>
      );
    },
  }),
  columnHelper.display({
    id: "status",
    header: () => (
      <FormattedMessage
        id="components.security.image-policies-table.ImagePoliciesTable.statusTitle"
        defaultMessage="Status"
      />
    ),
    meta: {
      label: "Status",
    },
    cell: ({ row }) => (
      <ResourceSyncBadge
        inDeletion={row.original.inDeletion}
        hasActiveCampaign={row.original.hasActiveCampaign}
      />
    ),
  }),
];

type ImagePoliciesTableProps = {
  className?: string;
  imagePoliciesRef: ImagePoliciesTable_ImagePolicyEdgeFragment$key;
  loading?: boolean;
  onLoadMore?: () => void;
  onSearchChange?: (text: string) => void;
  searchText?: string;
};

const ImagePoliciesTable = ({
  className,
  imagePoliciesRef,
  loading = false,
  onLoadMore,
  onSearchChange,
  searchText,
}: ImagePoliciesTableProps) => {
  const imagePoliciesFragment = useFragment(
    IMAGE_POLICIES_TABLE_FRAGMENT,
    imagePoliciesRef || null,
  );

  const imagePolicies = useMemo<TableRecord[]>(() => {
    return compact(imagePoliciesFragment?.edges?.map((e) => e?.node)) ?? [];
  }, [imagePoliciesFragment]);

  return (
    <InfiniteTable
      className={className}
      columns={columns}
      data={imagePolicies}
      loading={loading}
      onLoadMore={onLoadMore}
      columnVisibilityKey="imagePolicies-table"
      onSearchChange={onSearchChange}
      searchText={searchText}
    />
  );
};

export default ImagePoliciesTable;
