include "common";

def known_form_priority($config):
  .form_priority as $priority
  | if $priority != null and ($config.priority_options | index($priority)) != null then $priority else null end;

def add_item($config):
  {type: "add_item", content_id: .id, produto: $config.produto_by_repo[.repo], priority: known_form_priority($config)};

def priority_action($config):
  board_item($config.project) as $item
  | known_form_priority($config) as $priority
  | if $item != null and $item.priority == null and $priority != null
    then {type: "set_priority", item_id: $item.item_id, priority: $priority}
    else empty end;

def grace_seconds: 60;

def backlog_status: "Backlog";

def status_changed:
  .status_since != null and .status_created != null
  and ((.status_since | fromdate) - (.status_created | fromdate)) > grace_seconds;

def last_activity: [.updatedAt] + .linked_pr_updates | max;

def stale($config): days_between(last_activity; $config.now) > $config.stale_days;

def active_after_label($label):
  .labeled_at[$label] as $at
  | $at != null
    and (((.updatedAt | fromdate) - ($at | fromdate) > grace_seconds)
         or any(.linked_pr_updates[]; . > $at));

def stale_label_action($config):
  if has_label($config.stale_label) then
    (if active_after_label($config.stale_label) then {type: "remove_label", repo, number, label: $config.stale_label} else empty end)
  elif stale($config) then {type: "add_label", repo, number, label: $config.stale_label}
  else empty end;

def has_parent:
  .parent != null;

def hidden_from_board($config):
  has_parent or has_label($config.hide_label);

def issue_actions($config):
  (
    if hidden_from_board($config) then
      (board_item($config.project) | if . then {type: "remove_item", item_id} else empty end)
    elif on_board($config.project) then empty
    else add_item($config)
    end
  ),
  stale_label_action($config),
  (if hidden_from_board($config) then empty else priority_action($config) end);

def pr_actions($config):
  ((.linked or .dependabot or has_label($config.skip_label)) as $ok
   | board_item($config.project) as $item
   | (if $ok then "success" else "pending" end) as $state
   | (if ($state | ascii_upcase) != .card_link_state
      then {type: "set_status", repo, sha, state: $state}
      else empty end),
     (if $item == null then (if $ok then empty else add_item($config) end)
      elif .linked or .dependabot or ($ok and ($item | status_changed | not)) then {type: "remove_item", item_id: $item.item_id}
      else empty end));

def closed_pr_actions($config):
  board_item($config.project)
  | if . != null and (.archived | not) and (.status == null or .status == backlog_status)
    then {type: "archive_item", item_id}
    else empty end;

.config as $config
| [(.issues[] | issue_actions($config)), (.prs[] | pr_actions($config)), (.closed_prs[] | closed_pr_actions($config))]
