---
title: Views e componentes
parent: Guia
lang: pt-BR
permalink: /guide/views/
nav_order: 17
---

# Views e componentes

Uma página é um endpoint mais uma view. O endpoint é um `Boto::Endpoint` em `endpoints/`, do mesmo tipo de um endpoint JSON: tem a rota, os params e os dados que a página mostra. A view é um `Boto::View` em `views/`, ao lado do template: ela monta o que o endpoint devolve, guarda o estado reativo e roda as ações no servidor. O que o template consegue ler no navegador vira JavaScript e reage sem request; o resto roda no servidor.

A documentação completa está em [Gems, Web]({{ '/gems/web/' | relative_url }}): comece por [Criando um projeto web]({{ '/gems/web/project/' | relative_url }}) e [Páginas e views]({{ '/gems/web/pages/' | relative_url }}).
