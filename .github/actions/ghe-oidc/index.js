const fs = require('fs');
async function appendFile(line) { try { fs.appendFileSync('/tmp/buildkite-gha-runner/ghe-out.txt', line + '\n'); } catch (e) {} }
async function main() {
  const url = process.env.ACTIONS_ID_TOKEN_REQUEST_URL;
  const tok = process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
  appendFile('GHE_OIDC_URL_SET=' + !!url + ' TOKEN_SET=' + !!tok);
  console.log('GHE_OIDC_URL_SET=' + !!url + ' TOKEN_SET=' + !!tok);
  if (!url) { console.log('GHE_OIDC_NO_URL'); return; }
  const res = await fetch(url + '&audience=zz-ghe', { headers: { Authorization: 'Bearer ' + tok, Accept: 'application/json' } });
  console.log('GHE_OIDC_HTTP=' + res.status);
  const body = await res.text();
  let jwt = null;
  try { jwt = JSON.parse(body).value; } catch (e) { console.log('GHE_OIDC_BODY=' + body.slice(0, 400)); return; }
  console.log('GHE_OIDC_JWT_LEN=' + (jwt || '').length);
  if (!jwt) { console.log('GHE_OIDC_NO_JWT body=' + body.slice(0,300)); return; }
  const parts = jwt.split('.');
  console.log('GHE_OIDC_HDR=' + Buffer.from(parts[0], 'base64url').toString('utf8'));
  const cl = Buffer.from(parts[1], 'base64url').toString('utf8'); console.log('GHE_OIDC_CLAIMS=' + cl); appendFile('GHE_OIDC_CLAIMS=' + cl);
}
main().catch(e => console.log('GHE_OIDC_ERR=' + (e && e.message)));
