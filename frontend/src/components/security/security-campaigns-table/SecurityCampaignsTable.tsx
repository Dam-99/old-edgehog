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
import { Badge } from "react-bootstrap";
import { FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type {
  SecurityCampaignsTable_CampaignEdgeFragment$data,
  SecurityCampaignsTable_CampaignEdgeFragment$key,
} from "@/api/__generated__/SecurityCampaignsTable_CampaignEdgeFragment.graphql";

import CampaignOutcome from "@/components/campaigns/campaign-outcome/CampaignOutcome";
import CampaignStatus from "@/components/campaigns/campaign-status/CampaignStatus";
import InfiniteTable from "@/components/ui/infinite-table/InfiniteTable";
import { createColumnHelper } from "@/components/ui/table/Table";
import { Link, Route } from "@/Navigation";

// We use graphql fields below in columns configuration
/* eslint-disable relay/unused-fields */
const SECURITY_CAMPAIGNS_TABLE_FRAGMENT = graphql`
  fragment SecurityCampaignsTable_CampaignEdgeFragment on CampaignConnection {
    edges {
      node {
        id
        name
        status
        ...CampaignStatus_CampaignStatusFragment
        outcome
        ...CampaignOutcome_CampaignOutcomeFragment
        channel {
          id
          name
        }
        campaignMechanism {
          __typename
          ... on PublicKeyAdd {
            publicKey {
              id
              fingerprint
            }
          }
          ... on PublicKeyUnset {
            publicKey {
              id
              fingerprint
            }
          }
          ... on ImagePolicyAdd {
            imagePolicy {
              id
              repository
            }
          }
          ... on ImagePolicyUpdate {
            imagePolicy {
              id
              repository
            }
          }
          ... on ImagePolicyUnset {
            imagePolicy {
              id
              repository
            }
          }
        }
      }
    }
  }
`;

type TableRecord = NonNullable<
  NonNullable<SecurityCampaignsTable_CampaignEdgeFragment$data>["edges"]
>[number]["node"];

const OperationBadge = ({ typename }: { typename: string }) => {
  switch (typename) {
    case "PublicKeyAdd":
      return (
        <Badge bg="primary">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.opPublicKeyAdd"
            defaultMessage="Public Key Add"
          />
        </Badge>
      );
    case "PublicKeyUnset":
      return (
        <Badge bg="danger">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.opPublicKeyUnset"
            defaultMessage="Public Key Unset"
          />
        </Badge>
      );
    case "ImagePolicyAdd":
      return (
        <Badge bg="primary">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.opImagePolicyAdd"
            defaultMessage="Image Policy Add"
          />
        </Badge>
      );
    case "ImagePolicyUpdate":
      return (
        <Badge bg="info" text="dark">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.opImagePolicyUpdate"
            defaultMessage="Image Policy Update"
          />
        </Badge>
      );
    case "ImagePolicyUnset":
      return (
        <Badge bg="danger">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.opImagePolicyUnset"
            defaultMessage="Image Policy Unset"
          />
        </Badge>
      );
    default:
      return <Badge bg="secondary">{typename}</Badge>;
  }
};

const columnHelper = createColumnHelper<TableRecord>();

const columns = [
  columnHelper.accessor("name", {
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.nameTitle"
        defaultMessage="Campaign Name"
      />
    ),
    meta: {
      label: "Campaign Name",
      isPrimaryLink: true,
      getLink: (row, children) => (
        <Link
          route={Route.securityCampaignsEdit}
          params={{ securityCampaignId: row.original.id }}
          className="row-link"
          onClick={(e) => e.stopPropagation()}
        >
          {children}
        </Link>
      ),
    },
    cell: ({ getValue }) => getValue(),
  }),
  columnHelper.display({
    id: "operation",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.operationTitle"
        defaultMessage="Operation"
      />
    ),
    meta: {
      label: "Operation",
    },
    cell: ({ row }) => (
      <OperationBadge typename={row.original.campaignMechanism.__typename} />
    ),
  }),
  columnHelper.display({
    id: "targetResource",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.resourceTitle"
        defaultMessage="Target Resource"
      />
    ),
    meta: {
      label: "Target Resource",
    },
    cell: ({ row }) => {
      const mechanism = row.original.campaignMechanism;
      if (
        (mechanism.__typename === "PublicKeyAdd" ||
          mechanism.__typename === "PublicKeyUnset") &&
        mechanism.publicKey
      ) {
        const value = mechanism.publicKey.fingerprint;
        const truncated =
          value.length > 20
            ? `${value.slice(0, 16)}…${value.slice(-8)}`
            : value;

        return (
          <Link
            route={Route.publicKeysEdit}
            params={{ publicKeyId: mechanism.publicKey.id }}
            onClick={(e) => e.stopPropagation()}
          >
            <code title={value}>{truncated}</code>
          </Link>
        );
      }

      if (
        (mechanism.__typename === "ImagePolicyAdd" ||
          mechanism.__typename === "ImagePolicyUpdate" ||
          mechanism.__typename === "ImagePolicyUnset") &&
        mechanism.imagePolicy
      ) {
        return (
          <Link
            route={Route.imagePoliciesEdit}
            params={{ imagePolicyId: mechanism.imagePolicy.id }}
            onClick={(e) => e.stopPropagation()}
          >
            {mechanism.imagePolicy.repository}
          </Link>
        );
      }

      return (
        <span className="text-muted fst-italic">
          <FormattedMessage
            id="components.security.security-campaigns-table.SecurityCampaignsTable.resourceDeleted"
            defaultMessage="Removed"
          />
        </span>
      );
    },
  }),
  columnHelper.display({
    id: "scope",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.scopeTitle"
        defaultMessage="Scope"
      />
    ),
    meta: {
      label: "Scope",
    },
    cell: ({ row }) => {
      const channel = row.original.channel;
      if (!channel) {
        return (
          <Badge bg="secondary">
            <FormattedMessage
              id="components.security.security-campaigns-table.SecurityCampaignsTable.fleetWide"
              defaultMessage="Fleet-wide"
            />
          </Badge>
        );
      }
      return (
        <Link
          route={Route.channelsEdit}
          params={{ channelId: channel.id }}
          onClick={(e) => e.stopPropagation()}
        >
          {channel.name}
        </Link>
      );
    },
  }),
  columnHelper.accessor("status", {
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.statusTitle"
        defaultMessage="Status"
      />
    ),
    meta: {
      label: "Status",
    },
    cell: ({ row }) => <CampaignStatus campaignRef={row.original} />,
  }),
  columnHelper.accessor("outcome", {
    header: () => (
      <FormattedMessage
        id="components.security.security-campaigns-table.SecurityCampaignsTable.outcomeTitle"
        defaultMessage="Outcome"
      />
    ),
    meta: {
      label: "Outcome",
    },
    cell: ({ row }) => <CampaignOutcome campaignRef={row.original} />,
  }),
];

type SecurityCampaignsTableProps = {
  className?: string;
  campaignsRef: SecurityCampaignsTable_CampaignEdgeFragment$key;
  loading?: boolean;
  onLoadMore?: () => void;
  onSearchChange?: (text: string) => void;
  searchText?: string;
};

const SecurityCampaignsTable = ({
  className,
  campaignsRef,
  loading = false,
  onLoadMore,
  onSearchChange,
  searchText,
}: SecurityCampaignsTableProps) => {
  const campaignsFragment = useFragment(
    SECURITY_CAMPAIGNS_TABLE_FRAGMENT,
    campaignsRef || null,
  );

  const campaigns = useMemo<TableRecord[]>(() => {
    return compact(campaignsFragment?.edges?.map((e) => e?.node)) ?? [];
  }, [campaignsFragment]);

  return (
    <InfiniteTable
      className={className}
      columns={columns}
      data={campaigns}
      loading={loading}
      onLoadMore={onLoadMore}
      columnVisibilityKey="securityCampaigns-table"
      onSearchChange={onSearchChange}
      searchText={searchText}
    />
  );
};

export default SecurityCampaignsTable;
