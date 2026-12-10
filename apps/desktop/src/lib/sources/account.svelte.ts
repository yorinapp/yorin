/**
 * "From your account" on the Sources page: what the Yorin account has set up for this computer
 * (docs/setup-sync.md). The account store (`$lib/account/store.svelte`) fills `value` from the last setup plan; it
 * stays null, and the card hidden, while signed out, with the setting off, or with nothing to copy.
 */
export interface AccountSetupSummary {
  /** Items already set up on this computer. */
  done: number;
  /** Items the account has in all. */
  total: number;
  /** Items that need the user (a password, a private link). */
  needYou: number;
  /** Opens the review sheet. */
  review: () => void;
}

class AccountSetupStore {
  value = $state<AccountSetupSummary | null>(null);

  set(v: AccountSetupSummary | null) {
    this.value = v;
  }

  /** The card's text, or null when there is nothing to show (nothing to copy, or not signed in). */
  get line(): string | null {
    const v = this.value;
    if (!v || v.total <= 0) return null;
    return `${v.done} of ${v.total} set up${v.needYou ? ` · ${v.needYou} need you` : ''}`;
  }
}

export const accountSetup = new AccountSetupStore();
