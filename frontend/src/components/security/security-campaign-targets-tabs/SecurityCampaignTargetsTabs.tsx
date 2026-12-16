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
import { useEffect, useMemo, useState } from "react";
import { FormattedDate, FormattedMessage } from "react-intl";
import { graphql, usePaginationFragment } from "react-relay/hooks";
import { useParams } from "react-router-dom";

import type { SecurityCampaign_getCampaign_Query$data } from "@/api/__generated__/SecurityCampaign_getCampaign_Query.graphql";
import type { SecurityCampaignTargets_PaginationQuery } from "@/api/__generated__/SecurityCampaignTargets_PaginationQuery.graphql";
import type {
  SecurityCampaignTargetsTabs_TargetsFragment$data,
  SecurityCampaignTargetsTabs_TargetsFragment$key,
} from "@/api/__generated__/SecurityCampaignTargetsTabs_TargetsFragment.graphql";

import CampaignTargetStatus, {
  type CampaignTargetStatusType,
} from "@/components/campaigns/campaign-target-status/CampaignTargetStatus";
import Button from "@/components/ui/button/Button";
import InfiniteTable from "@/components/ui/infinite-table/InfiniteTable";
import SegmentedControl from "@/components/ui/segmented-control/SegmentedControl";
import Spinner from "@/components/ui/spinner/Spinner";
import { createColumnHelper } from "@/components/ui/table/Table";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import useRelayConnectionPagination from "@/hooks/useRelayConnectionPagination";
import { Link, Route, useNavigate } from "@/Navigation";

const SECURITY_CAMPAIGN_TARGETS_FRAGMENT = graphql`
  fragment SecurityCampaignTargetsTabs_TargetsFragment on Campaign
  @refetchable(queryName: "SecurityCampaignTargets_PaginationQuery")
  @argumentDefinitions(
    first: { type: "Int" }
    after: { type: "String" }
    filter: {
      type: "CampaignTargetFilterInput"
      defaultValue: { status: { eq: SUCCESSFUL } }
    }
  ) {
    campaignTargets(first: $first, after: $after, filter: $filter)
      @connection(key: "SecurityCampaignTargetsTabs_campaignTargets") {
      edges {
        node {
          id
          status
          retryCount
          latestAttempt
          completionTimestamp
          device {
            id
            name
          }
        }
      }
    }
  }
`;

type TargetRecord = NonNullable<
  NonNullable<
    SecurityCampaignTargetsTabs_TargetsFragment$data["campaignTargets"]
  >["edges"]
>[number]["node"];

const columnHelper = createColumnHelper<TargetRecord>();

const allColumns = [
  columnHelper.accessor("device.name", {
    id: "deviceName",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaign-targets-tabs.SecurityCampaignTargetsTabs.deviceNameTitle"
        defaultMessage="Device Name"
      />
    ),
    meta: {
      label: "Device Name",
      isPrimaryLink: true,
      getLink: (row, children) => (
        <Link
          route={Route.devicesEdit}
          params={{ deviceId: row.original.device.id }}
          className="row-link"
          onClick={(e) => e.stopPropagation()}
        >
          {children}
        </Link>
      ),
    },
    cell: ({ getValue }) => getValue(),
  }),
  columnHelper.accessor("retryCount", {
    id: "retryCount",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaign-targets-tabs.SecurityCampaignTargetsTabs.retryCountTitle"
        defaultMessage="Retries"
      />
    ),
    meta: {
      label: "Retries",
    },
    cell: ({ getValue }) => getValue(),
  }),
  columnHelper.accessor("latestAttempt", {
    id: "latestAttempt",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaign-targets-tabs.SecurityCampaignTargetsTabs.latestAttemptTitle"
        defaultMessage="Latest Attempt"
      />
    ),
    meta: {
      label: "Latest Attempt",
    },
    cell: ({ getValue }) => {
      const value = getValue();
      if (!value) return "—";
      return (
        <FormattedDate
          value={new Date(value)}
          year="numeric"
          month="long"
          day="numeric"
          hour="numeric"
          minute="numeric"
        />
      );
    },
  }),
  columnHelper.accessor("completionTimestamp", {
    id: "completionTimestamp",
    header: () => (
      <FormattedMessage
        id="components.security.security-campaign-targets-tabs.SecurityCampaignTargetsTabs.completionTimestampTitle"
        defaultMessage="Completion Time"
      />
    ),
    meta: {
      label: "Completion Time",
    },
    cell: ({ getValue }) => {
      const value = getValue();
      if (!value) return "—";
      return (
        <FormattedDate
          value={new Date(value)}
          year="numeric"
          month="long"
          day="numeric"
          hour="numeric"
          minute="numeric"
        />
      );
    },
  }),
];

const campaignTargetTabs: CampaignTargetStatusType[] = [
  "SUCCESSFUL",
  "FAILED",
  "IN_PROGRESS",
  "IDLE",
];

type ColumnId =
  "deviceName" | "retryCount" | "latestAttempt" | "completionTimestamp";

const visibleColumnsByTab: Record<CampaignTargetStatusType, ColumnId[]> = {
  IDLE: ["deviceName"],
  IN_PROGRESS: ["deviceName", "retryCount", "latestAttempt"],
  SUCCESSFUL: ["deviceName", "completionTimestamp"],
  FAILED: ["deviceName", "retryCount", "completionTimestamp"],
};

type SecurityCampaignTargetsTabsProps = {
  campaignRef: NonNullable<SecurityCampaign_getCampaign_Query$data["campaign"]>;
};

const SecurityCampaignTargetsTabs = ({
  campaignRef,
}: SecurityCampaignTargetsTabsProps) => {
  const { securityCampaignId = "", activeTab: urlTab } = useParams();
  const navigate = useNavigate();

  const activeTab = (urlTab as CampaignTargetStatusType) || "SUCCESSFUL";
  const [committedTab, setCommittedTab] = useState(activeTab);

  const { data, loadNext, hasNext, isLoadingNext, refetch } =
    usePaginationFragment<
      SecurityCampaignTargets_PaginationQuery,
      SecurityCampaignTargetsTabs_TargetsFragment$key
    >(SECURITY_CAMPAIGN_TARGETS_FRAGMENT, campaignRef);

  const isTabDataLoading = activeTab !== committedTab;

  useEffect(() => {
    refetch(
      {
        first: RECORDS_TO_LOAD_FIRST,
        filter: { status: { eq: activeTab } },
      },
      {
        fetchPolicy: "network-only",
        onComplete: () => {
          setCommittedTab(activeTab);
        },
      },
    );
  }, [activeTab, refetch]);

  const { onLoadMore } = useRelayConnectionPagination({
    hasNext,
    isLoadingNext,
    loadNext,
  });

  const targets = useMemo<TargetRecord[]>(
    () =>
      compact(data?.campaignTargets?.edges?.map((edge) => edge?.node)) ?? [],
    [data?.campaignTargets?.edges],
  );

  const columns = useMemo(() => {
    const visible = visibleColumnsByTab[committedTab];
    return allColumns.filter((col) => visible.includes(col.id as ColumnId));
  }, [committedTab]);

  return (
    <div>
      <div className="d-flex justify-content-between align-items-center mb-3 flex-wrap gap-2">
        <h5 className="mb-0">
          <FormattedMessage
            id="components.security.security-campaign-targets-tabs.SecurityCampaignTargetsTabs.title"
            defaultMessage="Campaign Targets"
          />
        </h5>

        <SegmentedControl
          activeId={activeTab}
          items={campaignTargetTabs}
          getItemId={(tab) => tab}
          onChange={(tab) =>
            navigate(
              {
                route: Route.securityCampaignsEdit,
                params: { securityCampaignId, activeTab: tab },
              },
              { replace: true },
            )
          }
          showControls
        >
          {(tab, isActive) => (
            <Button
              variant="text"
              className={`tab-button border-0 ${
                isActive ? "px-4 py-3 fw-bold active" : "px-4 py-2 text-muted"
              }`}
            >
              <CampaignTargetStatus status={tab} />
            </Button>
          )}
        </SegmentedControl>
      </div>

      {isTabDataLoading ? (
        <div className="d-flex justify-content-center py-4">
          <Spinner />
        </div>
      ) : (
        <InfiniteTable
          columns={columns}
          data={targets}
          loading={isLoadingNext}
          onLoadMore={onLoadMore}
          columnVisibilityKey={`securityCampaignTargets-${committedTab}`}
        />
      )}
    </div>
  );
};

export default SecurityCampaignTargetsTabs;
