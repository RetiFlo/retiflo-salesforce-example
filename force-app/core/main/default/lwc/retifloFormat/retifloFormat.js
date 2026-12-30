// Wording, for a person, of the values RetiFlo's API uses. A value this file
// does not know is shown as it is, so a status RetiFlo adds later still appears.

const FILING_LABELS = {
  single: "Single",
  married_filing_jointly: "Married filing jointly",
  married_filing_separately: "Married filing separately",
  head_of_household: "Head of household",
  qualifying_surviving_spouse: "Qualifying surviving spouse"
};

const STATUS_LABELS = {
  created: "Created (held)",
  invited: "Invited",
  expired: "Invitation expired",
  withdrawn: "Withdrawn",
  active: "Active",
  provisioned: "Provisioned (hands-off)",
  claimed: "Claimed",
  ended: "Ended"
};

export function filingLabel(value) {
  return FILING_LABELS[value] || value;
}

export function statusLabel(value) {
  return STATUS_LABELS[value] || value;
}

/** Wording for one compared value: field is its key in RetiFloClientProfile. */
export function valueLabel(field, value) {
  if (value === "" || value === null || value === undefined) {
    return "(blank)";
  }
  if (field === "filingStatus") {
    return filingLabel(value);
  }
  if (field === "hasPartner") {
    return value === "true" ? "Yes" : "No";
  }
  return value;
}
