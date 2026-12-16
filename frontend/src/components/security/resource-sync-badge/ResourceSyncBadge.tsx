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

import Spinner from "@/components/ui/spinner/Spinner";

type ResourceSyncBadgeProps = {
  inDeletion: boolean;
  hasActiveCampaign: boolean;
};

const ResourceSyncBadge = ({
  inDeletion,
  hasActiveCampaign,
}: ResourceSyncBadgeProps) => {
  if (inDeletion) {
    return (
      <Badge
        bg="warning"
        text="dark"
        className="d-inline-flex align-items-center gap-1"
      >
        {hasActiveCampaign && <Spinner size="sm" />}
        <FormattedMessage
          id="components.security.resource-sync-badge.ResourceSyncBadge.inDeletion"
          defaultMessage="In deletion"
        />
      </Badge>
    );
  }

  if (hasActiveCampaign) {
    return (
      <Badge
        bg="info"
        text="dark"
        className="d-inline-flex align-items-center gap-1"
      >
        <Spinner size="sm" />
        <FormattedMessage
          id="components.security.resource-sync-badge.ResourceSyncBadge.syncing"
          defaultMessage="Syncing"
        />
      </Badge>
    );
  }

  return (
    <Badge bg="success">
      <FormattedMessage
        id="components.security.resource-sync-badge.ResourceSyncBadge.active"
        defaultMessage="Active"
      />
    </Badge>
  );
};

export type { ResourceSyncBadgeProps };
export default ResourceSyncBadge;
