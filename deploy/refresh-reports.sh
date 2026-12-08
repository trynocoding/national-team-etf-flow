#!/usr/bin/env bash
set -euo pipefail

state_dir=${STATE_DIRECTORY:?Run with the ETF report systemd service}
checkout="$state_dir/repo"
python="$state_dir/venv/bin/python"
repo=ssh://git@ssh.github.com:443/trynocoding/national-team-etf-flow.git

export GIT_SSH_COMMAND="ssh -i $state_dir/deploy_key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$state_dir/known_hosts -o ConnectTimeout=15"
if [[ ! -d "$checkout/.git" ]]; then
  git clone --depth=1 --branch main "$repo" "$checkout"
fi
cd "$checkout"
git fetch --depth=1 origin main
# This checkout only holds generated reports. Discard an unpushed run before retrying.
git reset --hard FETCH_HEAD

"$python" refresh.py
"$python" refresh_broad.py

"$python" - <<'PY'
import re
import shutil
from pathlib import Path

date_badge = re.compile(r"数据日\s*(?:</?\w+[^>]*>\s*)*(\d{8})")
entries = {
    "国家队ETF每日净买入卖出报表.html": "index.html",
    "全市场宽基指数基金统计.html": "broad.html",
}
for source_name, entry_name in entries.items():
    source, entry = Path(source_name), Path(entry_name)
    previous = date_badge.search(entry.read_text(encoding="utf-8"))
    html = source.read_text(encoding="utf-8")
    current = date_badge.search(html)
    if current is None or "</html>" not in html:
        raise SystemExit(f"{source_name}: no complete report with a data date")
    if previous and current.group(1) < previous.group(1):
        raise SystemExit(f"{source_name}: data date moved from {previous.group(1)} to {current.group(1)}")
    shutil.copyfile(source, entry)
    print(f"{entry_name}: {current.group(1)}")
PY

git add -- index.html broad.html "国家队ETF每日净买入卖出报表.html" "全市场宽基指数基金统计.html" \
  _etf_shares_cache.json _kline_cache.json _broad_shares_cache.json _broad_kline_cache.json _broad_nav_cache.json
if git diff --cached --quiet; then
  echo '报表与缓存无变化'
  exit 0
fi
git -c user.name='ETF Report Publisher' -c user.email='etf-report-publisher@users.noreply.github.com' \
  commit -m 'Refresh daily ETF reports'
git push origin HEAD:main
