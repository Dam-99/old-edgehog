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

type PolicyTypeBadgeProps = {
  type: "REJECT" | "SIGNED_BY";
};

const PolicyTypeBadge = ({ type }: PolicyTypeBadgeProps) => {
  if (type === "REJECT") {
    return (
      <Badge bg="danger">
        <FormattedMessage
          id="components.security.policy-type-badge.PolicyTypeBadge.reject"
          defaultMessage="Reject"
        />
      </Badge>
    );
  }

  return (
    <Badge bg="primary">
      <FormattedMessage
        id="components.security.policy-type-badge.PolicyTypeBadge.signedBy"
        defaultMessage="Signed by"
      />
    </Badge>
  );
};

export type { PolicyTypeBadgeProps };
export default PolicyTypeBadge;
