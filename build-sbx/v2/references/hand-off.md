# Hand-off: checks the user runs

This skill never runs these commands. Give them to the user, filled in
with the Kit's names, when:

- a review or draft is done;
- the user asks how to build, run, or test the Kit.

The commands come from the Docker docs: `author/`, `build-an-agent/`, and
`patterns/` (see [sources.md](sources.md)). For any flag not shown here,
tell the user to check the command's `--help`.

## 1. Build

```console
docker buildx build -f <kit>/<kit>.yaml -t <kit>:dev <kit>/
```

- `-f` takes the descriptor, and the Kit directory is the build context.
- This step catches every **[invalid]** finding: an unknown key, an
  undeclared arg, or an inject domain missing from the allow list. Each
  error comes with a file and line.

## 2. Create a fresh sandbox

```console
sbx secret set <service>                     # once per credential service the Kit declares
sbx run --name <kit>-test-<n> ./<kit>        # a workload
sbx run --name <kit>-test-<n> docker.io/docker/sbx-kit-shell:1.0.0 --kit ./<kit>   # a mixin, on the shell workload
```

- **Use a new `--name` for every iteration.** Restarting an existing
  sandbox doesn't pick up edits to the Kit.
- To test a mixin on its real target, replace the shell workload with the
  workload the mixin is meant for.
- Approve a credential prompt only for a service the Kit is meant to use.
- **Test the arg bounds.** Pass `--kit-arg <kit>.<arg>=<value>`. A value
  outside the arg's `enum` or `pattern` must be refused at creation.
- **Check `sbx` support.** A required capability that this `sbx` release
  or target (local or cloud) doesn't support fails creation here.
  Compare against the support table in
  [capabilities.md](capabilities.md).

## 3. Check inside the sandbox

Run these from a shell in the sandbox. The shell workload in step 2 opens
one. For an agent workload, ask the agent to run them, or use `sbx exec`
(check `sbx exec --help` for its syntax).

| What static review can't prove | Command | Passes when |
|---|---|---|
| The installed version matches the `provides` pin | `<tool> --version` | It prints exactly the pinned version |
| No overlay file has a foreign owner | `find /usr/local /opt -xdev \( -nouser -o -nogroup \) -print` | It prints nothing. Add every directory the overlay ships to the path list. |
| Home ownership is intact | `stat -c '%u:%g %n' /home /home/agent` | `0:0 /home` and `1000:1000 /home/agent` |
| Every symlink resolves on this workload | `find /usr/local /opt -xtype l` | It prints nothing |
| The tool runs the way the agent launches it | `bash -c '<tool> --version'` | It succeeds. Non-interactive bash reads only `BASH_ENV`, as the agent launch does. |
| The tool's shared libraries are present | `ldd "$(command -v <tool>)" \| grep 'not found'` | It prints nothing |
| A mixin's `ENV` reached the agent | `printenv <KEY>` | It prints the value the recipe set |
| Undeclared hosts are refused | `curl -sSI https://<host-in-no-allow-list>` | The request fails, or the proxy refuses it |
| Declared runtime hosts work | `curl -sSI https://<runtime-allow-host>` | It connects |
| Install-only hosts are closed after setup | `curl -sSI https://<install-only-host>` | Refused on local. Cloud keeps install-phase access open. |
| A named credential holds a placeholder value | `printenv <apiKey.name>` | It is set, and it isn't the real secret |
| An inject-only credential is absent | `printenv` | No variable appears for it |

## 4. Report back

Ask the user to paste any failing output. Map each failure to the finding
or the declaration that explains it, and give the smallest change that
fixes it.
