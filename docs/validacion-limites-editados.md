# Validación de los límites editados de un plan

El [test de widgets «límites editados se muestran en confirmación y quedan en el plan activo»](../app/test/widget_test.dart#L119) comprueba que la app muestra los dos importes editados durante la activación de un plan. El cambio agrega este caso y dos funciones auxiliares para localizar y ajustar los deslizadores; no modifica el código de la app.

## Qué valida el test

1. En el editor, cambia el **límite por movimiento** de `US$500` a `US$300` y la **reserva en pesos** («Nunca tocar») de `$200.000` a `$250.000`. Comprueba que cada deslizador muestra el importe nuevo.
2. Después de simular el plan, abre la hoja de confirmación de «Activar mi plan» y comprueba que aparecen `US$300` y `$250.000 en pesos`, y que no aparecen los valores anteriores.
3. Confirma la activación y, en la pantalla que muestra «LO QUE TU AGENTE RESPETA», vuelve a comprobar que aparecen los importes editados y no los anteriores.

## Qué queda fuera

- **Ubicación exacta de cada importe:** las aserciones buscan texto en la pantalla; no verifican que cada valor aparezca junto a la etiqueta de su fila.
- **Persistencia real:** el flujo usa el repositorio local de demostración. No comprueba que el backend guarde los valores ni que se conserven al reiniciar la app.
- **Aplicación de los límites:** no ejecuta movimientos para comprobar que el agente respete el tope o la reserva.

## Resultado de la validación

| Comando desde `app` | Resultado |
| --- | --- |
| `flutter test --no-pub --reporter expanded test/widget_test.dart` | 7 aprobados, 0 fallas |
| `flutter test --no-pub --reporter expanded` | 74 aprobados, 0 fallas |

Se revisó el diff del checkout `feat/test-limites-editados`; `feat-tests` no figuraba entre las referencias disponibles. Las pruebas se ejecutaron desde una copia temporal de `app` para no generar artefactos en el proyecto original.
