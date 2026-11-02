"""Erro das contas externas (F6.1), convertido em JSON pela API.

Os serviços levantam [AccessError] com o status HTTP, um código estável
(para o cliente decidir o que fazer) e uma mensagem em português.
"""

from __future__ import annotations


class AccessError(Exception):
    def __init__(
        self,
        status: int,
        code: str,
        message: str,
        *,
        persist: bool = False,
    ) -> None:
        super().__init__(f"{status} {code}: {message}")
        self.status = status
        self.code = code
        self.message = message
        #: A transação deve ser confirmada mesmo com o erro (ex.: o registro
        #: de uma falha de login, que conta para o limite de tentativas).
        self.persist = persist

    def body(self) -> dict[str, dict[str, str]]:
        return {"error": {"code": self.code, "message": self.message}}
