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

import { screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";

import CreatePublicKey from "@/forms/CreatePublicKey";
import { renderWithProviders } from "@/setupTests";

describe("CreatePublicKey form", () => {
  it("submits valid label and PEM certificate", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    renderWithProviders(<CreatePublicKey onSubmit={onSubmit} />);

    const pem =
      "-----BEGIN CERTIFICATE-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\n-----END CERTIFICATE-----";

    await user.type(screen.getByLabelText("Label"), "Prod Signing Key");
    await user.type(screen.getByLabelText("X.509 Certificate (PEM)"), pem);
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).toHaveBeenCalledWith(
        { label: "Prod Signing Key", pem },
        expect.anything(),
      );
    });
  });

  it("submits valid PEM certificate when label is omitted", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    renderWithProviders(<CreatePublicKey onSubmit={onSubmit} />);

    const pem =
      "-----BEGIN CERTIFICATE-----\nMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\n-----END CERTIFICATE-----";

    await user.type(screen.getByLabelText("X.509 Certificate (PEM)"), pem);
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).toHaveBeenCalledWith(
        { label: "", pem },
        expect.anything(),
      );
    });
  });

  it("blocks submission when PEM certificate is invalid", async () => {
    const user = userEvent.setup();
    const onSubmit = vi.fn();

    renderWithProviders(<CreatePublicKey onSubmit={onSubmit} />);

    await user.type(screen.getByLabelText("Label"), "Bad Key");
    await user.type(
      screen.getByLabelText("X.509 Certificate (PEM)"),
      "not-a-certificate",
    );
    await user.click(screen.getByRole("button", { name: "Create" }));

    await waitFor(() => {
      expect(onSubmit).not.toHaveBeenCalled();
    });
  });
});
