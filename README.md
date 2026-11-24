# DeepSeekChat

Flutter 多端 DeepSeek 客户端（Android / iOS / Windows / macOS）。

## 常用链接

| 用途 | 链接 |
|------|------|
| 查余额 / 交易流水 | https://platform.deepseek.com/transactions |
| 思考模式 API 文档 | https://api-docs.deepseek.com/zh-cn/guides/thinking_mode |

## 思考模式要点

模型在最终回答前会先输出思维链（`reasoning_content`），默认开启，`effort` 默认为 `high`。

### 开关与强度（OpenAI 兼容）

```json
{
  "thinking": { "type": "enabled" },
  "reasoning_effort": "high"
}
```

- `thinking.type`：`enabled` / `disabled`
- `reasoning_effort`：`low` / `high` / `max`（`minimal`→low，`medium`→high，`ultra`→max）
- OpenAI SDK 需把 `thinking` 放进 `extra_body`

### 行为注意

- 思考模式下 `temperature` / `presence_penalty` / `frequency_penalty` 不生效
- 思维链与正文同级返回：`reasoning_content` + `content`
- **无 tools**：下一轮不必回传 `reasoning_content`（传了也会被忽略）
- **有 tools**：后续请求必须完整回传 `reasoning_content`，否则 400

### 本项目对应

- 普通深度思考 → `deepseek-reasoner`
- 联网 / 读链接 / 文件 → `deepseek-flash`，并用 `thinking.type` 控制深度思考搜索
- Base URL：`https://api.deepseek.com`
