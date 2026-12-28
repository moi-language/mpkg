# MON v1 no Moil e no mpkg

Esta análise usa o Moil `0.1.0-preview.13` do SDK Windows, revisão
`f6c9a79d711d6672cf4db896dbbd4067f1e6f3cc`. O manifesto da instalação
identifica a revisão exata. O checkout local do compilador pode divergir.

## Três usos do formato

| Uso | Produtor | Conteúdo e leitura |
| --- | --- | --- |
| Objeto | `moilang.library.serialization.mon.Mon.encode` | Campos inteiros e booleanos, assinaturas e operações. A biblioteca valida os dados em `Mon.decode`. |
| Biblioteca de fontes | `moil mon pack` | Uma ou mais unidades Moi com nomes, pacotes e fontes. A inspeção lista os nomes qualificados. |
| Dicionário de biblioteca compilada | `moil build --emit-mon` | Declarações sem os corpos compilados, índices de ligação e SHA-256 do arquivo MlBC correspondente. |

O cabeçalho comum começa com os bytes `4D 4F 4E 01`. No quinto byte,
zero indica uma biblioteca. O leitor de objetos trata esse valor como
inválido. Para bibliotecas, o sexto byte escolhe o formato do conteúdo.

| Valor | Conteúdo |
| --- | --- |
| 0 | Fontes sem compressão |
| 1 | Fontes com compressão LZ |
| 2 | Dicionário vinculado a MlBC sem compressão |
| 3 | Dicionário vinculado a MlBC com compressão LZ |

O compilador grava o tamanho descomprimido em três bytes e o Adler-32
em quatro. Os formatos 2 e 3 acrescentam 64 caracteres hexadecimais do
SHA-256 da imagem. O leitor limita o conteúdo descomprimido a 4 MiB e
aceita de 1 a 1.024 unidades. Valida UTF-8, nomes, relação com o pacote
raiz, duplicatas e ausência de `main` nas unidades de biblioteca.

## Como o mpkg usa o MON

O índice do registro e `mod.lock` identificam cada fonte por SHA-256.
Após validar o arquivo `.moipkg`, o adaptador cria uma cópia temporária
com o nome original, por exemplo `Mondas.moi`. Esse nome determina a
unidade exportada. O adaptador empacota, confere o nome qualificado com
`mon inspect` e publica o arquivo em `libs/.moil-<sha256-do-fonte>-Mondas.mon`.

O hash no nome permanece estável mesmo quando o empacotamento altera
os bytes. O Adler-32 detecta corrupção acidental do arquivo MON. A
verificação do SHA-256 do fonte continua necessária. O Moil preview.13
usa os arquivos `.moipkg` da raiz para resolver `mod.lock`.

No projeto consumidor, os comandos abaixo conferem os arquivos sem
executar código da dependência.

```powershell
Get-ChildItem -Force libs -Filter '*.mon' | ForEach-Object {
    moil mon inspect $_.FullName
}
```

No teste de `mondas 0.1.0`, o compilador identificou `mondas.Mondas`
(11.051 bytes) e `mondas.WorkbookZip` (3.706 bytes). Uma biblioteca única
com os dois fontes ocupou 14.461 bytes. O mpkg mantém um arquivo por
exportação para preservar a correspondência com os hashes do registro.
A inspeção valida o arquivo. A checagem de tipos ocorre na compilação.

## Biblioteca com bytecode

Para distribuir uma implementação compilada, use uma entrada que importe
as unidades da biblioteca. O compilador exclui a própria entrada do
dicionário. Exemplo com uma entrada que importa `demo.math.Answer` e
chama um método dessa classe.

```powershell
moil build Main.moi --emit-mon demo.math -o Answer.mlbc
moil mon inspect Answer.mon
```

O teste produziu um dicionário de 187 bytes e uma imagem de 158 bytes.
O SHA-256 embutido no dicionário coincidiu com o da imagem. Para esse
fluxo o SDK oferece `mpkg install Answer.mon` com o MlBC ao lado. O
dicionário gerado por `--emit-mon` depende dessa imagem para executar os
métodos. O arquivo gerado por `mon pack` preserva os fontes.

## Implementação consultada

- [MonCommand.moi](https://github.com/moislang/moil/blob/f6c9a79d711d6672cf4db896dbbd4067f1e6f3cc/bootstrap/src/project/MonCommand.moi) implementa empacotamento, inspeção e geração do dicionário.
- [MonArchive.moi](https://github.com/moislang/moil/blob/f6c9a79d711d6672cf4db896dbbd4067f1e6f3cc/bootstrap/src/project/MonArchive.moi) valida e descomprime bibliotecas.
- [MonLink.moi](https://github.com/moislang/moil/blob/f6c9a79d711d6672cf4db896dbbd4067f1e6f3cc/bootstrap/src/pipeline/MonLink.moi) liga as declarações aos métodos da imagem.
- [Mon.moi](https://github.com/moislang/moil/blob/f6c9a79d711d6672cf4db896dbbd4067f1e6f3cc/bootstrap/library/serialization/mon/Mon.moi) codifica e decodifica objetos.
