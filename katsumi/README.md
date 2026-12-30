# Natsuki — migração para GDScript

Projeto para Godot 4.7.2, baseado no ZIP, no Python e no SQLite enviados por Marcos. O app roda GDScript e o addon SQLite; não precisa executar Python nem Termux. A geração de respostas continua dependendo da Groq e de internet.

## Abrir no celular

1. Extraia este ZIP em uma pasta nova. Preserve a pasta antiga até concluir o teste.
2. No Godot, importe `natsuki/project.godot` e execute a cena principal.
3. Em **Configurar**, cole uma chave Groq válida e toque em **Salvar configuração**. O modelo inicial é `openai/gpt-oss-120b`, como no GD enviado.

A chave que estava no script original foi removida desta versão. Recomenda-se revogá-la no painel da Groq e usar uma nova. A configuração fica em `user://natsuki_config.cfg`, dentro dos dados do aplicativo. Isso não é um cofre criptografado.

Teste primeiro: diga uma frase curta e depois pergunte “Qual foi minha última mensagem?”. Esse recall é local e deve citar sua frase anterior, não a própria pergunta. Depois feche e reabra o projeto e confira se as mensagens permanecem.

Se funcionar, informe **Fim desse código 1**. Se falhar, envie **ERRO no código 1** com o texto vermelho do painel do Godot ou a mensagem mostrada na interface.

## Voz Fish Audio

A voz agora está integrada em `scripts/natsuki_voice.gd`. Em **Configurar**, cole a chave **Fish Audio** (não a Groq), mantenha **Falar respostas automaticamente** ativado e toque em **Salvar configuração**. Reabra Configurar e use **Testar voz** para testar sem uma conversa Groq.

O modelo `s2.1-pro-free`, o ID `baad479a92804b6e9e169d1d75d85dbd` e as tags de humor foram mantidos do Python recebido. Se sua conta usava variáveis de ambiente para outros valores, preencha esses valores nos campos correspondentes. O acesso atual ao modelo depende da Fish; não foi verificado com uma chave real.

A chave antes lida de `Fish.txt` deve ser colada nesse campo. O APK não tenta acessar automaticamente a pasta Download do Termux. O áudio MP3 é decodificado e reproduzido pelo próprio Godot, sem mpv, Termux ou aplicativo externo. Há um botão **Parar voz**. Uma mensagem nova interrompe a voz anterior; erros da voz aparecem separados dos erros de conversa. O app aguarda o MP3 completo antes de tocar, como a implementação Python.

Esta atualização preserva o banco existente e a configuração Groq. Para aplicar ao projeto anterior, feche sua execução e substitua apenas `scripts/main.gd` e acrescente `scripts/natsuki_voice.gd`. Também pode importar o projeto completo. Não apague os dados do Godot Editor.

## Banco existente

`data/natsuki.db` é uma cópia byte a byte do banco anexado separadamente. Na primeira execução ele é copiado para `user://natsuki.db`. Se já existir um banco nesse caminho, ele é usado sem ser substituído pelo banco do pacote.

Antes das rotinas de manutenção, a migração cria uma cópia de segurança `user://natsuki.db.pre_gd.bak` uma única vez. O banco do projeto permanece intacto. As tabelas originais e seus IDs são preservados; duas tabelas auxiliares foram acrescentadas para controle da migração.

Godot Editor e APK instalado possuem diretórios `user://` diferentes. O APK novo começa com o banco incluído em `data/`, não importa automaticamente os dados recentes do Editor nem os do Termux. Antes de trocar de ambiente, leve uma cópia atual do banco. Este pacote não implementa ainda uma interface de importação/exportação de banco.

## Controles

- **Enviar**: análise seletiva de memória seguida da conversa. Cumprimentos simples fazem apenas a chamada de conversa.
- **Retomar análises**: processa até três análises pendentes, com até cinco tentativas registradas por item. Faz chamadas à API. Análises antigas não alteram retroativamente o humor nem substituem um fato atual diferente com a mesma chave.
- **Consolidar**: revisa no máximo um grupo de episódios por chamada. Pode usar a API; valida IDs e grava proveniência na mesma transação. Não acontece continuamente em segundo plano.
- **Diagnóstico local**: contagens do banco e tokens contabilizados pela API. Não chama a rede.

Não existem loops de análise, câmera, áudio ou captura de tela em repouso. O modo de baixo uso de CPU do Godot está ativado. Isso não equivale a um serviço Android em segundo plano, e consumo real no A23 ainda precisa ser medido.

## APK

Há um preset Android ARM64 com permissão de internet e inclusão explícita do banco, dos prompts e dos schemas. Será necessário instalar os templates de exportação correspondentes ao seu Godot. O APK não foi compilado nem testado nesta entrega. Primeiro valide o projeto pelo botão Executar.

## Organização

| Arquivo | Responsabilidade |
| --- | --- |
| `scripts/main.gd` | Interface, configuração e envio |
| `scripts/natsuki_service.gd` | `conversar()`, Groq, análise, fila, consolidação e reconciliação |
| `scripts/natsuki_store.gd` | Persistência dos sistemas migrados e validação transacional |
| `scripts/natsuki_database.gd` | Habit Core e utilitários existentes do GD |
| `scripts/natsuki_brain.gd` | Identidade e comportamento social existentes, com prompt compacto |
| `data/` | Banco inicial, prompts e schemas |
| `tests/` | Testes de desenvolvimento; excluídos do APK |

Veja `MIGRACAO.md` para as diferenças deliberadas e `VALIDACAO.txt` para os resultados. Não é uma tradução linha por linha nem uma garantia de respostas idênticas ao Python.
