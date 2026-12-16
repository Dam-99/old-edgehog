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

import { Badge } from "react-bootstrap";
import { FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type { SecurityCampaignForm_CampaignFragment$key } from "@/api/__generated__/SecurityCampaignForm_CampaignFragment.graphql";

import CampaignOutcome from "@/components/campaigns/campaign-outcome/CampaignOutcome";
import CampaignStatus from "@/components/campaigns/campaign-status/CampaignStatus";
import Col from "@/components/ui/col/Col";
import { FormRow } from "@/components/ui/form-row/FormRow";
import Row from "@/components/ui/row/Row";
import { Link, Route } from "@/Navigation";

const SECURITY_CAMPAIGN_FORM_FRAGMENT = graphql`
  fragment SecurityCampaignForm_CampaignFragment on Campaign {
    ...CampaignStatus_CampaignStatusFragment
    ...CampaignOutcome_CampaignOutcomeFragment
    channel {
      id
      name
    }
    campaignMechanism {
      __typename
      ... on PublicKeyAdd {
        maxFailurePercentage
        maxInProgressOperations
        requestRetries
        requestTimeoutSeconds
        publicKey {
          id
          fingerprint
        }
      }
      ... on PublicKeyUnset {
        maxFailurePercentage
        maxInProgressOperations
        requestRetries
        requestTimeoutSeconds
        publicKey {
          id
          fingerprint
        }
      }
      ... on ImagePolicyAdd {
        maxFailurePercentage
        maxInProgressOperations
        requestRetries
        requestTimeoutSeconds
        imagePolicy {
          id
          repository
        }
      }
      ... on ImagePolicyUpdate {
        maxFailurePercentage
        maxInProgressOperations
        requestRetries
        requestTimeoutSeconds
        imagePolicy {
          id
          repository
        }
      }
      ... on ImagePolicyUnset {
        maxFailurePercentage
        maxInProgressOperations
        requestRetries
        requestTimeoutSeconds
        imagePolicy {
          id
          repository
        }
      }
    }
  }
`;

interface Props {
  campaignRef: SecurityCampaignForm_CampaignFragment$key;
}

const SecurityCampaignForm = ({ campaignRef }: Props) => {
  const campaign = useFragment(SECURITY_CAMPAIGN_FORM_FRAGMENT, campaignRef);
  const { channel, campaignMechanism } = campaign;

  const isPublicKey =
    campaignMechanism.__typename === "PublicKeyAdd" ||
    campaignMechanism.__typename === "PublicKeyUnset";
  const isImagePolicy =
    campaignMechanism.__typename === "ImagePolicyAdd" ||
    campaignMechanism.__typename === "ImagePolicyUpdate" ||
    campaignMechanism.__typename === "ImagePolicyUnset";

  if (!isPublicKey && !isImagePolicy) {
    return null;
  }

  return (
    <Row>
      <Col lg>
        <FormRow
          id="security-campaign-status"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.statusLabel"
              defaultMessage="Status"
            />
          }
        >
          <CampaignStatus campaignRef={campaign} />
        </FormRow>

        <FormRow
          id="security-campaign-outcome"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.outcomeLabel"
              defaultMessage="Outcome"
            />
          }
        >
          <CampaignOutcome campaignRef={campaign} />
        </FormRow>

        <FormRow
          id="security-campaign-scope"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.scopeLabel"
              defaultMessage="Scope"
            />
          }
        >
          {channel ? (
            <Link route={Route.channelsEdit} params={{ channelId: channel.id }}>
              {channel.name}
            </Link>
          ) : (
            <Badge bg="secondary">
              <FormattedMessage
                id="forms.SecurityCampaignForm.fleetWide"
                defaultMessage="Fleet-wide"
              />
            </Badge>
          )}
        </FormRow>

        {isPublicKey && (
          <FormRow
            id="security-campaign-public-key"
            label={
              <FormattedMessage
                id="forms.SecurityCampaignForm.publicKeyLabel"
                defaultMessage="Public Key"
              />
            }
          >
            {campaignMechanism.publicKey ? (
              <Link
                route={Route.publicKeysEdit}
                params={{ publicKeyId: campaignMechanism.publicKey.id }}
              >
                <code className="text-break">
                  {campaignMechanism.publicKey.fingerprint}
                </code>
              </Link>
            ) : (
              <span className="text-muted fst-italic">
                <FormattedMessage
                  id="forms.SecurityCampaignForm.resourceRemoved"
                  defaultMessage="Removed"
                />
              </span>
            )}
          </FormRow>
        )}

        {isImagePolicy && (
          <FormRow
            id="security-campaign-image-policy"
            label={
              <FormattedMessage
                id="forms.SecurityCampaignForm.imagePolicyLabel"
                defaultMessage="Image Policy"
              />
            }
          >
            {campaignMechanism.imagePolicy ? (
              <Link
                route={Route.imagePoliciesEdit}
                params={{ imagePolicyId: campaignMechanism.imagePolicy.id }}
              >
                {campaignMechanism.imagePolicy.repository}
              </Link>
            ) : (
              <span className="text-muted fst-italic">
                <FormattedMessage
                  id="forms.SecurityCampaignForm.resourceRemoved"
                  defaultMessage="Removed"
                />
              </span>
            )}
          </FormRow>
        )}
      </Col>

      <Col lg>
        <FormRow
          id="security-campaign-max-in-progress"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.maxInProgressOperationsLabel"
              defaultMessage="Max Pending Operations"
            />
          }
        >
          {campaignMechanism.maxInProgressOperations}
        </FormRow>

        <FormRow
          id="security-campaign-max-failure"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.maxFailurePercentageLabel"
              defaultMessage="Max Failures"
            />
          }
        >
          {campaignMechanism.maxFailurePercentage}%
        </FormRow>

        <FormRow
          id="security-campaign-retries"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.requestRetriesLabel"
              defaultMessage="Request Retries"
            />
          }
        >
          {campaignMechanism.requestRetries}
        </FormRow>

        <FormRow
          id="security-campaign-timeout"
          label={
            <FormattedMessage
              id="forms.SecurityCampaignForm.requestTimeoutSecondsLabel"
              defaultMessage="Request Timeout"
            />
          }
        >
          <FormattedMessage
            id="forms.SecurityCampaignForm.timeoutSecondsValue"
            defaultMessage="{seconds} seconds"
            values={{ seconds: campaignMechanism.requestTimeoutSeconds }}
          />
        </FormRow>
      </Col>
    </Row>
  );
};

export default SecurityCampaignForm;
