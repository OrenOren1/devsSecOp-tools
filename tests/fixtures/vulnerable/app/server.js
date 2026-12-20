// Deliberately insecure fixture: the self-test proves the SAST gate blocks it.
import { ClientSecretCredential } from "@azure/identity";
export async function handler(loadSecret, send) {
  const value = await loadSecret();
  console.log("loaded secret", value);
  try { JSON.parse("{"); } catch (err) { send(500, { error: err.message }); }
  return new ClientSecretCredential("tenant", "client", process.env.CLIENT_SECRET);
}
