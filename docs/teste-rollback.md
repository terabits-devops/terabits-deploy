# Teste do deploy e do rollback

Teste do `deploy/deploy.sh` feito em 27/12/2026, rodando com Docker de verdade (Docker Desktop).
A ideia foi provar que o script publica um app a partir da imagem do GHCR e que volta sozinho
pra versão anterior quando a versão nova não funciona.

**Responsável:** André César

## O que o deploy.sh faz

| Comando | O que acontece |
|---|---|
| `deploy <app> <imagem> <porta>` | Baixa a imagem, troca o container e testa o `/health` por até 60s |
| (versão nova falhou) | Remove a versão nova e religa a anterior sozinho (rollback automático) |
| `rollback <app>` | Volta na mão pra última versão que funcionou |
| `historico <app>` | Mostra cada deploy com data, versão e resultado |
| `status <app>` | Mostra o que está rodando agora |

## Cenário do teste

1. Publicar o Sistema Biblioteca usando a imagem que o pipeline gerou no GHCR.
2. Simular uma versão quebrada. Usei a imagem do `nginx`, que sobe normal mas não tem a rota `/health`.
3. Conferir se o script percebe a falha e volta sozinho pra biblioteca.
4. Conferir o histórico e o status.

## 1. Deploy da biblioteca

```bash
./deploy/deploy.sh deploy biblioteca ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b 8000
```

```
[2026-12-27 10:35:15] Baixando a imagem ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
Status: Downloaded newer image for ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
[2026-12-27 10:35:41] Subindo a nova versão na porta 8000
[2026-12-27 10:36:29] DEPLOY CONCLUÍDO: biblioteca está no ar com ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
```

Resultado: a biblioteca abriu em `http://localhost:8000`. ✅

## 2. Versão quebrada e rollback automático

```bash
./deploy/deploy.sh deploy biblioteca nginx:alpine 8000 80 /health
```

```
[2026-12-27 10:39:14] Baixando a imagem nginx:alpine
[2026-12-27 10:39:30] Versão atual no ar: ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
[2026-12-27 10:39:35] Subindo a nova versão na porta 8000
[2026-12-27 10:40:40] FALHA: a nova versão não respondeu em http://localhost:8000/health
[2026-12-27 10:40:40] Últimas linhas do log do container:
"GET /health HTTP/1.1" 404 154 "-" "curl/8.16.0" "-"
(... a mesma linha 404 se repete a cada tentativa ...)
[2026-12-27 10:40:42] ROLLBACK AUTOMÁTICO: voltando para ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
[2026-12-27 10:40:45] Rollback concluído: biblioteca voltou para ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
```

Resultado: o script tentou o `/health` por cerca de 60s, todas as tentativas deram 404,
ele marcou como falha e voltou pra biblioteca em 3 segundos. ✅

## 3. Histórico e status

```bash
./deploy/deploy.sh historico biblioteca
./deploy/deploy.sh status biblioteca
```

```
2026-12-27 10:36:29 ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b OK
2026-12-27 10:40:42 nginx:alpine FALHOU
2026-12-27 10:40:45 ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b ROLLBACK

Versão registrada: ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b
NAMES        IMAGE                                                                                 STATUS              PORTS
biblioteca   ghcr.io/terabits-devops/sistema-biblioteca:917a6561e8ff20e435bbe604ebceeefd8f39ee3b   Up About a minute   0.0.0.0:8000->8000/tcp
```

Resultado: o histórico registrou as três etapas e a biblioteca continuou no ar. ✅

## Conclusão

| Item | Resultado |
|---|---|
| Deploy a partir da imagem do GHCR | ✅ Funcionou |
| Healthcheck no `/health` | ✅ Detectou a versão quebrada (404) |
| Rollback automático | ✅ Voltou pra versão anterior em 3s |
| Histórico de versões | ✅ Registrou OK, FALHOU e ROLLBACK |

## Como usar com outro app

Qualquer app pode usar o script, desde que:

1. tenha uma imagem Docker publicada no GHCR (o `ci.yml` já publica quando a pasta tem `Dockerfile`)
2. responda numa rota de saúde, por exemplo `/health` retornando status 200

```bash
./deploy/deploy.sh deploy <nome-do-app> ghcr.io/terabits-devops/<imagem>:<tag> <porta> [porta-do-container] [rota-de-saude]
./deploy/deploy.sh rollback <nome-do-app>
```

O teste foi feito no meu PC com Docker Desktop. Na VM o funcionamento é o mesmo, só precisa do Docker instalado.
