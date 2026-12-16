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

import {
  type ReactNode,
  Suspense,
  useCallback,
  useEffect,
  useMemo,
  useState,
} from "react";
import { Card } from "react-bootstrap";
import { ErrorBoundary } from "react-error-boundary";
import { FormattedDate, FormattedMessage } from "react-intl";
import {
  graphql,
  type PreloadedQuery,
  useMutation,
  usePreloadedQuery,
  useQueryLoader,
  useSubscription,
} from "react-relay/hooks";
import { useParams } from "react-router-dom";

import type { SecurityCampaign_campaignTargetsUpdated_Subscription } from "@/api/__generated__/SecurityCampaign_campaignTargetsUpdated_Subscription.graphql";
import type { SecurityCampaign_campaignUpdated_Subscription } from "@/api/__generated__/SecurityCampaign_campaignUpdated_Subscription.graphql";
import type {
  SecurityCampaign_getCampaign_Query,
  SecurityCampaign_getCampaign_Query$data,
} from "@/api/__generated__/SecurityCampaign_getCampaign_Query.graphql";
import type { SecurityCampaign_pauseCampaign_Mutation } from "@/api/__generated__/SecurityCampaign_pauseCampaign_Mutation.graphql";
import type { SecurityCampaign_resumeCampaign_Mutation } from "@/api/__generated__/SecurityCampaign_resumeCampaign_Mutation.graphql";

import CampaignScheduledAlert from "@/components/campaigns/campaign-scheduled-alert/CampaignScheduledAlert";
import CampaignStatsChart from "@/components/campaigns/campaign-stats-chart/CampaignStatsChart";
import DeleteCampaignModal from "@/components/campaigns/delete-campaign-modal/DeleteCampaignModal";
import SecurityCampaignTargetsTabs from "@/components/security/security-campaign-targets-tabs/SecurityCampaignTargetsTabs";
import Alert from "@/components/ui/alert/Alert";
import Button from "@/components/ui/button/Button";
import Center from "@/components/ui/center/Center";
import Col from "@/components/ui/col/Col";
import Icon from "@/components/ui/icon/Icon";
import Page from "@/components/ui/page/Page";
import Result from "@/components/ui/result/Result";
import Row from "@/components/ui/row/Row";
import Spinner from "@/components/ui/spinner/Spinner";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import SecurityCampaignForm from "@/forms/SecurityCampaignForm";
import { Link, Route, useNavigate } from "@/Navigation";

/* eslint-disable relay/unused-fields */
const GET_CAMPAIGN_QUERY = graphql`
  query SecurityCampaign_getCampaign_Query(
    $securityCampaignId: ID!
    $first: Int!
    $after: String
    $filter: CampaignTargetFilterInput = { status: { eq: SUCCESSFUL } }
  ) {
    campaign(id: $securityCampaignId) {
      id
      name
      status
      scheduledAtTimestamp
      ...SecurityCampaignForm_CampaignFragment
      ...CampaignStatsChart_CampaignStatsChartFragment
      ...SecurityCampaignTargetsTabs_TargetsFragment
        @arguments(first: $first, after: $after, filter: $filter)
    }
  }
`;

const PAUSE_CAMPAIGN_MUTATION = graphql`
  mutation SecurityCampaign_pauseCampaign_Mutation($id: ID!) {
    pauseCampaign(id: $id) {
      result {
        id
        status
      }
      errors {
        message
      }
    }
  }
`;

const RESUME_CAMPAIGN_MUTATION = graphql`
  mutation SecurityCampaign_resumeCampaign_Mutation($id: ID!) {
    resumeCampaign(id: $id) {
      result {
        id
        status
      }
      errors {
        message
      }
    }
  }
`;

const CAMPAIGN_UPDATE_SUBSCRIPTION = graphql`
  subscription SecurityCampaign_campaignUpdated_Subscription($id: ID!) {
    campaign(id: $id) {
      updated {
        id
        name
        status
        outcome
        scheduledAtTimestamp
        idleTargetCount
        inProgressTargetCount
        failedTargetCount
        successfulTargetCount
      }
    }
  }
`;

const CAMPAIGN_TARGETS_UPDATED_SUBSCRIPTION = graphql`
  subscription SecurityCampaign_campaignTargetsUpdated_Subscription(
    $campaignId: ID!
  ) {
    campaignTargetsByCampaign(campaignId: $campaignId) {
      updated {
        id
        device {
          id
          name
        }
        status
        retryCount
        latestAttempt
        completionTimestamp
      }
    }
  }
`;

type CampaignActionsProps = {
  securityCampaignId: string;
  campaignData: NonNullable<
    SecurityCampaign_getCampaign_Query$data["campaign"]
  >;
  setErrorFeedback: (feedback: ReactNode) => void;
};

const CampaignActions = ({
  securityCampaignId,
  campaignData,
  setErrorFeedback,
}: CampaignActionsProps) => {
  const { status } = campaignData;

  const [pauseCampaign, isPausing] =
    useMutation<SecurityCampaign_pauseCampaign_Mutation>(
      PAUSE_CAMPAIGN_MUTATION,
    );
  const [resumeCampaign, isResuming] =
    useMutation<SecurityCampaign_resumeCampaign_Mutation>(
      RESUME_CAMPAIGN_MUTATION,
    );

  const handlePauseCampaign = useCallback(() => {
    pauseCampaign({
      variables: { id: securityCampaignId },
      onCompleted(_data, errors) {
        if (!errors || errors.length === 0 || errors[0].code === "not_found") {
          setErrorFeedback(null);
          return;
        }
        setErrorFeedback(
          errors
            .map(({ fields, message }) =>
              fields.length ? `${fields.join(" ")} ${message}` : message,
            )
            .join(". \n"),
        );
      },
      onError() {
        setErrorFeedback(
          <FormattedMessage
            id="pages.SecurityCampaign.pauseErrorFeedback"
            defaultMessage="Could not pause the campaign, please try again."
          />,
        );
      },
    });
  }, [securityCampaignId, pauseCampaign, setErrorFeedback]);

  const handleResumeCampaign = useCallback(() => {
    resumeCampaign({
      variables: { id: securityCampaignId },
      onCompleted(_data, errors) {
        if (!errors || errors.length === 0 || errors[0].code === "not_found") {
          setErrorFeedback(null);
          return;
        }
        setErrorFeedback(
          errors
            .map(({ fields, message }) =>
              fields.length ? `${fields.join(" ")} ${message}` : message,
            )
            .join(". \n"),
        );
      },
      onError() {
        setErrorFeedback(
          <FormattedMessage
            id="pages.SecurityCampaign.resumeErrorFeedback"
            defaultMessage="Could not resume the campaign, please try again."
          />,
        );
      },
    });
  }, [securityCampaignId, resumeCampaign, setErrorFeedback]);

  if (status === "PAUSED" || status === "PAUSING") {
    return (
      <Button
        variant="success"
        size="sm"
        onClick={handleResumeCampaign}
        disabled={isResuming || status === "PAUSING"}
        className="ms-2"
      >
        <Icon icon="play" className="me-2" />
        <FormattedMessage
          id="pages.SecurityCampaign.resumeButton"
          defaultMessage="Resume"
        />
      </Button>
    );
  }

  if (status === "IN_PROGRESS") {
    return (
      <Button
        variant="warning"
        size="sm"
        onClick={handlePauseCampaign}
        disabled={isPausing}
        className="ms-2"
      >
        <Icon icon="pause" className="me-2" />
        <FormattedMessage
          id="pages.SecurityCampaign.pauseButton"
          defaultMessage="Pause"
        />
      </Button>
    );
  }

  return null;
};

type SecurityCampaignContentProps = {
  securityCampaignId: string;
  getCampaignQuery: PreloadedQuery<SecurityCampaign_getCampaign_Query>;
};

const SecurityCampaignContent = ({
  securityCampaignId,
  getCampaignQuery,
}: SecurityCampaignContentProps) => {
  const navigate = useNavigate();
  const [errorFeedback, setErrorFeedback] = useState<ReactNode>(null);
  const [showDeleteModal, setShowDeleteModal] = useState(false);

  const queryData = usePreloadedQuery<SecurityCampaign_getCampaign_Query>(
    GET_CAMPAIGN_QUERY,
    getCampaignQuery,
  );
  const { campaign } = queryData;

  useSubscription<SecurityCampaign_campaignUpdated_Subscription>(
    useMemo(
      () => ({
        subscription: CAMPAIGN_UPDATE_SUBSCRIPTION,
        variables: { id: securityCampaignId },
      }),
      [securityCampaignId],
    ),
  );

  useSubscription<SecurityCampaign_campaignTargetsUpdated_Subscription>(
    useMemo(
      () => ({
        subscription: CAMPAIGN_TARGETS_UPDATED_SUBSCRIPTION,
        variables: { campaignId: securityCampaignId },
      }),
      [securityCampaignId],
    ),
  );

  const scheduledDate = campaign?.scheduledAtTimestamp
    ? new Date(campaign.scheduledAtTimestamp)
    : null;
  const isValidScheduledDate =
    scheduledDate && !Number.isNaN(scheduledDate.getTime());
  const shouldShowScheduledAlert = campaign?.status === "SCHEDULED";

  const formattedScheduledDate = isValidScheduledDate ? (
    <FormattedDate value={scheduledDate} dateStyle="medium" timeStyle="short" />
  ) : (
    campaign?.scheduledAtTimestamp
  );

  if (!campaign) {
    return (
      <Result.NotFound
        title={
          <FormattedMessage
            id="pages.SecurityCampaign.notFound.title"
            defaultMessage="Security Campaign not found."
          />
        }
      >
        <Link route={Route.securityCampaigns}>
          <FormattedMessage
            id="pages.SecurityCampaign.notFound.message"
            defaultMessage="Return to the Security Campaigns list."
          />
        </Link>
      </Result.NotFound>
    );
  }

  return (
    <Page>
      <Page.Header title={campaign.name}>
        <CampaignActions
          securityCampaignId={securityCampaignId}
          campaignData={campaign}
          setErrorFeedback={setErrorFeedback}
        />
      </Page.Header>
      <Page.Main>
        <Alert
          show={!!errorFeedback}
          variant="danger"
          onClose={() => setErrorFeedback(null)}
          dismissible
        >
          {errorFeedback}
        </Alert>

        <CampaignScheduledAlert
          show={shouldShowScheduledAlert}
          scheduledAt={campaign.scheduledAtTimestamp}
          isValidScheduledDate={!!isValidScheduledDate}
          formattedScheduledDate={formattedScheduledDate}
          onDelete={() => setShowDeleteModal(true)}
        />

        <Card className="h-100 border-0 p-3 shadow-sm mb-3">
          <Row>
            <Col lg={9}>
              <SecurityCampaignForm campaignRef={campaign} />
            </Col>
            <Col lg={3}>
              <CampaignStatsChart campaignRef={campaign} />
            </Col>
          </Row>
        </Card>

        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <SecurityCampaignTargetsTabs campaignRef={campaign} />

          {showDeleteModal && (
            <DeleteCampaignModal
              campaignToDelete={campaign}
              onCancel={() => setShowDeleteModal(false)}
              onSuccess={() => {
                setShowDeleteModal(false);
                navigate({ route: Route.securityCampaigns });
              }}
              setErrorFeedback={setErrorFeedback}
            />
          )}
        </Card>
      </Page.Main>
    </Page>
  );
};

const SecurityCampaignPage = () => {
  const { securityCampaignId = "" } = useParams();

  const [getCampaignQuery, getCampaign] =
    useQueryLoader<SecurityCampaign_getCampaign_Query>(GET_CAMPAIGN_QUERY);

  const fetchCampaign = useCallback(() => {
    getCampaign(
      {
        securityCampaignId,
        first: RECORDS_TO_LOAD_FIRST,
        filter: { status: { eq: "SUCCESSFUL" } },
      },
      { fetchPolicy: "store-and-network" },
    );
  }, [getCampaign, securityCampaignId]);

  useEffect(fetchCampaign, [fetchCampaign]);

  return (
    <Suspense
      fallback={
        <Center data-testid="page-loading">
          <Spinner />
        </Center>
      }
    >
      <ErrorBoundary
        FallbackComponent={({ resetErrorBoundary }) => (
          <Center data-testid="page-error">
            <Page.LoadingError onRetry={resetErrorBoundary} />
          </Center>
        )}
        onReset={fetchCampaign}
      >
        {getCampaignQuery && (
          <SecurityCampaignContent
            securityCampaignId={securityCampaignId}
            getCampaignQuery={getCampaignQuery}
          />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default SecurityCampaignPage;
