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

import { Badge, Card, Table } from "react-bootstrap";
import { FormattedMessage, useIntl } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type { SecurityTab_security$key } from "@/api/__generated__/SecurityTab_security.graphql";

import Stack from "@/components/ui/stack/Stack";
import { Tab } from "@/components/ui/tabs/Tabs";

const DEVICE_SECURITY_FRAGMENT = graphql`
  fragment SecurityTab_security on Device {
    capabilities
    availablePublicKeys {
      id
      status
    }
    availableImagePolicies {
      id
      status
    }
  }
`;

const DeviceStatusBadge = ({ status }: { status: string | null }) => {
  switch (status) {
    case "Present":
      return (
        <Badge bg="success">
          <FormattedMessage
            id="components.fleet.devices.tabs.security-tab.SecurityTab.statusPresent"
            defaultMessage="Present"
          />
        </Badge>
      );
    case "Missing":
      return (
        <Badge bg="warning" text="dark">
          <FormattedMessage
            id="components.fleet.devices.tabs.security-tab.SecurityTab.statusMissing"
            defaultMessage="Missing"
          />
        </Badge>
      );
    case "Error":
      return (
        <Badge bg="danger">
          <FormattedMessage
            id="components.fleet.devices.tabs.security-tab.SecurityTab.statusError"
            defaultMessage="Error"
          />
        </Badge>
      );
    default:
      return <Badge bg="secondary">{status ?? "—"}</Badge>;
  }
};

interface DeviceSecurityTabProps {
  deviceRef: SecurityTab_security$key;
}

const DeviceSecurityTab = ({ deviceRef }: DeviceSecurityTabProps) => {
  const intl = useIntl();
  const { capabilities, availablePublicKeys, availableImagePolicies } =
    useFragment(DEVICE_SECURITY_FRAGMENT, deviceRef);

  const supportsPublicKeys = capabilities.includes("PUBLIC_KEYS");
  const supportsImagePolicies = capabilities.includes("IMAGE_POLICIES");

  if (!supportsPublicKeys && !supportsImagePolicies) {
    return null;
  }

  return (
    <Tab
      className="pt-3 d-flex flex-column flex-grow-1"
      eventKey="device-security-tab"
      title={intl.formatMessage({
        id: "components.fleet.devices.tabs.security-tab.SecurityTab.title",
        defaultMessage: "Security",
      })}
    >
      <Stack gap={3}>
        {supportsPublicKeys && (
          <Card className="gap-2 border-0 shadow-sm p-4">
            <h5 className="mb-3">
              <FormattedMessage
                id="components.fleet.devices.tabs.security-tab.SecurityTab.publicKeysTitle"
                defaultMessage="Available Public Keys"
              />
            </h5>
            {availablePublicKeys && availablePublicKeys.length > 0 ? (
              <Table responsive hover className="mb-0">
                <thead>
                  <tr>
                    <th>
                      <FormattedMessage
                        id="components.fleet.devices.tabs.security-tab.SecurityTab.keyFingerprintCol"
                        defaultMessage="Fingerprint"
                      />
                    </th>
                    <th>
                      <FormattedMessage
                        id="components.fleet.devices.tabs.security-tab.SecurityTab.statusCol"
                        defaultMessage="Status"
                      />
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {availablePublicKeys.map((item, idx) => (
                    <tr key={item.id ?? idx}>
                      <td>
                        <code className="text-break">{item.id ?? "—"}</code>
                      </td>
                      <td>
                        <DeviceStatusBadge status={item.status} />
                      </td>
                    </tr>
                  ))}
                </tbody>
              </Table>
            ) : (
              <p className="text-muted mb-0">
                <FormattedMessage
                  id="components.fleet.devices.tabs.security-tab.SecurityTab.noPublicKeys"
                  defaultMessage="No public keys reported by this device."
                />
              </p>
            )}
          </Card>
        )}

        {supportsImagePolicies && (
          <Card className="gap-2 border-0 shadow-sm p-4">
            <h5 className="mb-3">
              <FormattedMessage
                id="components.fleet.devices.tabs.security-tab.SecurityTab.imagePoliciesTitle"
                defaultMessage="Available Image Policies"
              />
            </h5>
            {availableImagePolicies && availableImagePolicies.length > 0 ? (
              <Table responsive hover className="mb-0">
                <thead>
                  <tr>
                    <th>
                      <FormattedMessage
                        id="components.fleet.devices.tabs.security-tab.SecurityTab.registryIdCol"
                        defaultMessage="Registry ID"
                      />
                    </th>
                    <th>
                      <FormattedMessage
                        id="components.fleet.devices.tabs.security-tab.SecurityTab.statusCol"
                        defaultMessage="Status"
                      />
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {availableImagePolicies.map((item, idx) => (
                    <tr key={item.id ?? idx}>
                      <td>
                        <code className="text-break">{item.id ?? "—"}</code>
                      </td>
                      <td>
                        <DeviceStatusBadge status={item.status} />
                      </td>
                    </tr>
                  ))}
                </tbody>
              </Table>
            ) : (
              <p className="text-muted mb-0">
                <FormattedMessage
                  id="components.fleet.devices.tabs.security-tab.SecurityTab.noImagePolicies"
                  defaultMessage="No image policies reported by this device."
                />
              </p>
            )}
          </Card>
        )}
      </Stack>
    </Tab>
  );
};

export default DeviceSecurityTab;
