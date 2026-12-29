# Gateway key

Only needed for the [full lab](../docs/full-lab.md). Copy the template and paste a LiteLLM virtual key,
scoped and revocable, never the master key:

```bash
cp .secret/litellm.env.example .secret/litellm.env
```

`litellm.env` is ignored by git and loaded by `lib/log.sh`. In the Incus instance it goes to
`/root/lab/.secret/litellm.env`.
