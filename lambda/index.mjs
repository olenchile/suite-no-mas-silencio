// Lambda Handler — No + Silencio Reportes
// Runtime: Node.js 20.x | Free Tier: 1M req/mes + 400K GB-s gratis
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
} from "@aws-sdk/lib-dynamodb";
import { randomUUID } from "crypto";

const client = new DynamoDBClient({ region: process.env.AWS_REGION });
const ddb = DynamoDBDocumentClient.from(client);
const TABLE = "no-mas-silencio-reportes";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

export const handler = async (event) => {
  const method = event.requestContext?.http?.method ?? event.httpMethod;

  // Preflight CORS
  if (method === "OPTIONS") {
    return { statusCode: 204, headers: CORS, body: "" };
  }

  try {
    // ── POST /reportes → Guardar nuevo reporte ──────────────────────────
    if (method === "POST") {
      const body = JSON.parse(event.body ?? "{}");

      const item = {
        id: randomUUID(),
        fecha: new Date().toISOString(),
        nombre_victima: body.nombre_victima ?? "No indica",
        tipo: body.tipo ?? "No especificado",
        edad: body.edad ?? "No indica",
        descripcion: body.descripcion ?? "Sin detalle",
        apoyo_familiar: body.apoyo_familiar ?? "",
        familiar_nombre: body.familiar_nombre ?? "",
        familiar_telefono: body.familiar_telefono ?? "",
        familiar_canal: body.familiar_canal ?? "",
        contacto_nombre: body.nombre_victima ?? body.contacto_nombre ?? "Sin nombre",
        contacto_medio: body.contacto_medio ?? "No especificado",
        canal_preferido: body.canal_preferido ?? "No especificado",
        status: "new",
      };

      await ddb.send(new PutCommand({ TableName: TABLE, Item: item }));

      return {
        statusCode: 201,
        headers: { ...CORS, "Content-Type": "application/json" },
        body: JSON.stringify({ ok: true, id: item.id }),
      };
    }

    // ── GET /reportes → Listar reportes (solo admin) ────────────────────
    if (method === "GET") {
      // Verificar PIN de admin vía query param ?pin=XXXX
      const pin = event.queryStringParameters?.pin ?? "";
      if (pin !== (process.env.ADMIN_PIN ?? "1234")) {
        return {
          statusCode: 401,
          headers: { ...CORS, "Content-Type": "application/json" },
          body: JSON.stringify({ ok: false, error: "No autorizado" }),
        };
      }

      const result = await ddb.send(
        new ScanCommand({
          TableName: TABLE,
          Limit: 100,
        })
      );

      // Ordenar por fecha desc
      const items = (result.Items ?? []).sort(
        (a, b) => new Date(b.fecha) - new Date(a.fecha)
      );

      return {
        statusCode: 200,
        headers: { ...CORS, "Content-Type": "application/json" },
        body: JSON.stringify({ ok: true, reportes: items }),
      };
    }

    // ── PUT /reportes → Marcar reporte como leído ───────────────────────
    if (method === "PUT") {
      const pin = event.queryStringParameters?.pin ?? "";
      if (pin !== (process.env.ADMIN_PIN ?? "1234")) {
        return {
          statusCode: 401,
          headers: { ...CORS, "Content-Type": "application/json" },
          body: JSON.stringify({ ok: false, error: "No autorizado" }),
        };
      }

      const body = JSON.parse(event.body ?? "{}");
      const { DynamoDBClient: DDB2 } = await import("@aws-sdk/client-dynamodb");
      const { UpdateCommand } = await import("@aws-sdk/lib-dynamodb");

      await ddb.send(
        new (await import("@aws-sdk/lib-dynamodb")).UpdateCommand({
          TableName: TABLE,
          Key: { id: body.id },
          UpdateExpression: "SET #s = :s",
          ExpressionAttributeNames: { "#s": "status" },
          ExpressionAttributeValues: { ":s": "read" },
        })
      );

      return {
        statusCode: 200,
        headers: { ...CORS, "Content-Type": "application/json" },
        body: JSON.stringify({ ok: true }),
      };
    }

    return {
      statusCode: 405,
      headers: CORS,
      body: JSON.stringify({ error: "Método no permitido" }),
    };
  } catch (err) {
    console.error("Lambda error:", err);
    return {
      statusCode: 500,
      headers: { ...CORS, "Content-Type": "application/json" },
      body: JSON.stringify({ ok: false, error: "Error interno del servidor" }),
    };
  }
};
