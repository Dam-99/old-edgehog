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

import { useState } from "react";
import { describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

import type { NetworkOptionFormData } from "@/forms/validation";
import { emptyNetworkOptionFormData } from "@/lib/network-options";
import { renderWithProviders } from "@/setupTests";
import NetworkOptionInput from "./NetworkOptionInput";

const ControlledNetworkOptionInput = ({
  initialValue,
  networkLabel = "frontend-net",
  onChange,
}: {
  initialValue: NetworkOptionFormData;
  networkLabel?: string | null;
  onChange?: (value: NetworkOptionFormData) => void;
}) => {
  const [value, setValue] = useState(initialValue);

  return (
    <NetworkOptionInput
      id="network-option-container-1-net-1"
      networkLabel={networkLabel}
      value={value}
      onChange={(nextValue) => {
        setValue(nextValue);
        onChange?.(nextValue);
      }}
    />
  );
};

describe("NetworkOptionInput", () => {
  it("renders the network label above the radio toggle with no collapse or fields by default", () => {
    renderWithProviders(
      <ControlledNetworkOptionInput
        initialValue={emptyNetworkOptionFormData("net-1")}
      />,
    );

    const label = screen.getByText("frontend-net");
    const noConfigRadio = screen.getByRole("radio", { name: "No config" });

    expect(label).toBeVisible();
    expect(noConfigRadio).toBeChecked();
    expect(
      label.compareDocumentPosition(noConfigRadio) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(
      screen.getByRole("radio", { name: "Options override" }),
    ).not.toBeChecked();
    expect(screen.queryByRole("button")).not.toBeInTheDocument();
    expect(screen.queryByRole("icon")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("IPv4 address")).not.toBeInTheDocument();
  });

  it("turns the network header into a collapse toggle on Options override without resetting mode when collapsed", async () => {
    const onChange = vi.fn();

    renderWithProviders(
      <ControlledNetworkOptionInput
        initialValue={emptyNetworkOptionFormData("net-1")}
        onChange={onChange}
      />,
    );

    await userEvent.click(
      screen.getByRole("radio", { name: "Options override" }),
    );

    expect(onChange).toHaveBeenLastCalledWith(
      expect.objectContaining({ networkId: "net-1", enabled: true }),
    );

    const headerButton = screen.getByRole("button", { name: "frontend-net" });
    const overrideRadio = screen.getByRole("radio", {
      name: "Options override",
    });
    const ipv4Input = screen.getByLabelText("IPv4 address");

    expect(overrideRadio).toBeChecked();
    expect(ipv4Input).toBeVisible();
    expect(headerButton).toHaveAttribute("aria-expanded", "true");
    expect(headerButton).toHaveClass("btn-sm");
    expect(within(headerButton).getByRole("icon")).toBeVisible();
    expect(
      headerButton.compareDocumentPosition(overrideRadio) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();
    expect(
      overrideRadio.compareDocumentPosition(ipv4Input) &
        Node.DOCUMENT_POSITION_FOLLOWING,
    ).toBeTruthy();

    onChange.mockClear();
    await userEvent.click(headerButton);

    expect(headerButton).toHaveAttribute("aria-expanded", "false");
    expect(onChange).not.toHaveBeenCalled();
    expect(
      screen.getByRole("radio", { name: "Options override" }),
    ).toBeVisible();
    expect(
      screen.getByRole("radio", { name: "Options override" }),
    ).toBeChecked();

    await userEvent.click(headerButton);
    expect(headerButton).toHaveAttribute("aria-expanded", "true");
    expect(
      screen.getByRole("radio", { name: "Options override" }),
    ).toBeChecked();

    await userEvent.click(screen.getByRole("radio", { name: "No config" }));

    expect(onChange).toHaveBeenLastCalledWith(
      expect.objectContaining({ networkId: "net-1", enabled: false }),
    );
    expect(screen.getByRole("radio", { name: "No config" })).toBeChecked();
    expect(
      screen.queryByRole("button", { name: "frontend-net" }),
    ).not.toBeInTheDocument();
  });

  it("renders validation feedback for invalid IPv4, MAC, DNS, and prefix length inputs", async () => {
    renderWithProviders(
      <ControlledNetworkOptionInput
        initialValue={{
          ...emptyNetworkOptionFormData("net-1"),
          enabled: true,
          dnsNames: [""],
        }}
      />,
    );

    await userEvent.type(screen.getByLabelText("IPv4 address"), "bad-ip");
    await userEvent.type(screen.getByLabelText("MAC address"), "bad-mac");
    await userEvent.type(screen.getByLabelText("IP prefix length"), "33");

    const textboxes = screen.getAllByRole("textbox");
    await userEvent.type(textboxes[textboxes.length - 1], "-bad-dns");

    expect(screen.getByText("Must be a valid IPv4 address.")).toBeVisible();
    expect(screen.getByText("Must be a valid MAC address.")).toBeVisible();
    expect(screen.getByText("Must be less than or equal to 32.")).toBeVisible();
    expect(screen.getByText("Must be a valid DNS name.")).toBeVisible();
  });
});
