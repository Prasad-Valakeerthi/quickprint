// Shared sign-in for the owner pages. The session is remembered on this device.
async function requireOwner() {
  const { data: { session } } = await db.auth.getSession();
  if (session) {
    const { data: shop, error } = await db.from("shops").select("*")
      .eq("owner_id", session.user.id).limit(1).maybeSingle();
    if (error) { alert(error.message); throw error; }
    return { session, shop };
  }
  document.body.insertAdjacentHTML("beforeend", `
    <div class="fixed inset-0 bg-slate-900/70 flex items-center justify-center p-4 z-50">
      <form id="auth-form" class="bg-white rounded-2xl p-6 w-full max-w-xs space-y-3">
        <h2 class="text-lg font-bold">Owner sign in</h2>
        <input name="username" required autocapitalize="none" autocomplete="username" placeholder="Username" aria-label="Username" class="w-full border rounded-lg p-2.5">
        <input name="password" type="password" required minlength="8" autocomplete="current-password" placeholder="Password (8+ characters)" aria-label="Password" class="w-full border rounded-lg p-2.5">
        <p id="auth-msg" role="alert" class="text-sm text-red-600"></p>
        <button value="in" class="w-full bg-indigo-600 text-white font-bold py-2.5 rounded-lg">Sign in</button>
        <button value="up" class="w-full text-sm text-indigo-700 underline">Create owner account</button>
      </form>
    </div>`);
  document.getElementById("auth-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const form = new FormData(e.target);
    const name = form.get("username").trim().toLowerCase();
    // Supabase needs an email, so one is built from the username. No mail is sent to it.
    const login = {
      email: name.includes("@") ? name : name + "@prasad-valakeerthi.github.io",
      password: form.get("password")
    };
    const up = e.submitter?.value === "up";
    const { data, error } = up ? await db.auth.signUp(login) : await db.auth.signInWithPassword(login);
    if (!error && data.session) return location.reload();
    document.getElementById("auth-msg").textContent = error ? error.message : "Turn off Confirm email in Supabase, delete this user there, then try again.";
  });
  return new Promise(() => {});
}

async function signOut() {
  await db.auth.signOut();
  location.reload();
}

// Inside app.html the tabs replace each page header.
if (window !== top) document.head.insertAdjacentHTML("beforeend", "<style>header{display:none!important}</style>");
