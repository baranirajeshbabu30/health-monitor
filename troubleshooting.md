# Production Troubleshooting: 502 Bad Gateway

## Scenario
A production API returns 502 Bad Gateway immediately after deployment. Nginx cannot obtain a valid upstream response.

Example environment: Ubuntu, Nginx, NestJS, port 3002, PM2 or systemd. Replace `my-api`, the project path, and branch with actual deployment values. Run diagnostic commands on the Linux server, not macOS.

## 1. Check Nginx
```bash
sudo systemctl status nginx --no-pager
sudo nginx -t
sudo journalctl -u nginx -n 100 --no-pager
sudo tail -n 100 /var/log/nginx/error.log
```
Check whether Nginx is running, its configuration is valid, and its error log reports upstream failures.

## 2. Check the backend
For PM2 (run as the deployment user):
```bash
pm2 list
pm2 describe my-api
pm2 logs my-api --err --lines 100 --nostream
```
For a systemd-managed backend instead:
```bash
sudo systemctl status my-api --no-pager
sudo journalctl -u my-api -n 100 --no-pager
sudo journalctl -u my-api -p err -n 100 --no-pager
```
Look for startup errors, missing configuration, database failures, or dependency errors.

## 3. Check ports and upstream response
```bash
sudo ss -ltnp
sudo ss -ltnp 'sport = :3002'
sudo nginx -T 2>&1 | grep -nE 'proxy_pass|upstream|listen'
curl -i --max-time 10 http://127.0.0.1:3002/health
curl -i --max-time 10 http://127.0.0.1/health
```
Use the actual health endpoint and virtual host. If Nginx requires a hostname, use `curl -i -H 'Host: api.example.com' http://127.0.0.1/health` with the actual hostname. A 404 may still demonstrate that the backend responds, but is not a successful health check. No listener on port 3002 indicates the backend is not listening there.

## 4. Check disk and memory
```bash
df -h
df -i
free -h
uptime
ps aux --sort=-%mem | head -n 10
sudo journalctl -k -n 100 --no-pager
```
Check for full filesystems, exhausted inodes, low available memory, and out-of-memory events. Do not delete production logs or files blindly.

## 5. Inspect the deployed Git revision
```bash
cd /path/to/api
git status --short
git branch --show-current
git rev-parse HEAD
git log -5 --oneline
git show --stat HEAD
git fetch origin
```
Confirm the exact bad deployed commit, target branch, and last known good revision from deployment records. Do not assume HEAD is the bad commit if other deployments or commits have occurred.

## 6. Safely revert the bad commit
Perform this in a clean development/maintenance clone, not directly on a live server. The example branch is `development`; use the actual deployment branch. Coordinate with the team and pause competing deployments. Check for incompatible database migrations before reverting.
```bash
git switch development
git pull --ff-only origin development
git status --short
git log -5 --oneline
BAD_COMMIT=$(git rev-parse HEAD)
git show --stat "$BAD_COMMIT"
```
Only continue if the working tree is clean and BAD_COMMIT is confirmed to be the ordinary (non-merge) commit that caused the incident.
```bash
git revert --no-edit "$BAD_COMMIT"
git log -3 --oneline
git status --short
```
If conflicts occur, stop and review; `git revert --abort` cancels the in-progress revert. Merge commits need separate parent selection and review. Run the project's tests/build and obtain required approvals before pushing.
```bash
git push origin development
```
If the branch is protected, push a revert branch and open a pull request instead. Git revert creates a new commit and preserves history. Do not use `git reset --hard` or `git push --force` for this shared-branch rollback.

## 7. Redeploy and verify
Prefer the normal CI/CD pipeline or known-good release artifact. For a manual NestJS deployment, only if this is the established deployment procedure and after checking migration compatibility, use the following on the server (a staged build is safer than rebuilding a live directory):
```bash
cd /path/to/api
git status --short
git pull --ff-only origin development
npm ci
npm run build
```
Stop if any command fails. Restart only the actual backend process using its configured process manager:
```bash
pm2 restart my-api
# OR, for systemd:
# sudo systemctl restart my-api
```
Nginx does not need restarting for an application-only rollback. If its configuration was changed, validate it before reloading:
```bash
sudo nginx -t && sudo systemctl reload nginx
```
Verify:
```bash
sudo ss -ltnp 'sport = :3002'
curl -fsS --max-time 10 http://127.0.0.1:3002/health
curl -fsS --max-time 10 https://api.example.com/health
sudo tail -n 100 /var/log/nginx/error.log
```
Confirm the real public endpoint returns the expected response and fresh errors are absent. Monitor application logs and record the incident timeline, bad commit, revert commit, and root cause.

## Limitations
Commands are examples for the assumed stack, not commands executed on production. Git revert does not undo database migrations, environment changes, or external side effects. Use the project's approved deployment and database recovery procedures.
