import QtQuick
import qs.modules.common
import qs.modules.common.functions as CF

ApiStrategy {
    property bool isThinking: false
    property string pendingToolName: ""
    property string pendingToolArgs: ""
    property int inputTokens: -1
    readonly property string localImagePrefix: "__LOCAL_IMAGE_FILE__:"

    function buildEndpoint(model: AiModel): string {
        return model.endpoint;
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        const hasPendingFile = (filePath && filePath.length > 0);
        let formattedMessages = [];

        for (let i = 0; i < messages.length; i++) {
            const message = messages[i];
            const isLastMessage = (i === messages.length - 1);
            const role = (message.role === "assistant") ? "assistant" : "user";

            let imagePath = "";
            if (isLastMessage && hasPendingFile) {
                imagePath = CF.FileUtils.trimFileProtocol(filePath);
            } else if (message.localFilePath && message.localFilePath.length > 0) {
                imagePath = CF.FileUtils.trimFileProtocol(message.localFilePath);
            }

            let content;
            if (imagePath.length > 0 && role === "user") {
                content = [
                    {
                        "type": "image",
                        "source": {
                            "type": "base64",
                            "media_type": "image/png",
                            "data": `${localImagePrefix}${imagePath}`
                        }
                    },
                    {
                        "type": "text",
                        "text": message.rawContent || "Describe this image."
                    }
                ];
            } else {
                content = message.rawContent || " ";
            }

            // Merge consecutive messages of the same role as Anthropic requires alternating roles
            if (formattedMessages.length > 0 && formattedMessages[formattedMessages.length - 1].role === role) {
                const prev = formattedMessages[formattedMessages.length - 1];
                if (typeof prev.content === "string" && typeof content === "string") {
                    prev.content += "\n\n" + content;
                } else {
                    const prevArr = Array.isArray(prev.content) ? prev.content : [{ "type": "text", "text": String(prev.content) }];
                    const curArr = Array.isArray(content) ? content : [{ "type": "text", "text": String(content) }];
                    prev.content = prevArr.concat(curArr);
                }
            } else {
                formattedMessages.push({ "role": role, "content": content });
            }
        }

        let baseData = {
            "model": model.model,
            "max_tokens": 4096,
            "system": systemPrompt,
            "messages": formattedMessages,
            "stream": true,
            "temperature": Math.min(1.0, Math.max(0.0, temperature)),
        };
        if (tools && tools.length > 0) {
            baseData.tools = tools;
        }
        return model.extraParams ? Object.assign({}, baseData, model.extraParams) : baseData;
    }

    function buildAuthorizationHeader(apiKeyEnvVarName: string): string {
        return `-H "x-api-key: \$\{${apiKeyEnvVarName}\}" -H "anthropic-version: 2023-06-01"`;
    }

    function buildScriptFileSetup(filePath) {
        return 'AI_TMP_DIR="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/quickshell/ai"\nmkdir -p -m 700 -- "$AI_TMP_DIR"\n';
    }

    function finalizeScriptContent(scriptContent: string): string {
        if (!scriptContent.includes(localImagePrefix)) {
            return scriptContent;
        }

        const dataMarker = " --data '";
        const markerIndex = scriptContent.lastIndexOf(dataMarker);
        if (markerIndex === -1) return scriptContent;

        const beforeData = scriptContent.substring(0, markerIndex);
        let afterData = scriptContent.substring(markerIndex + dataMarker.length);
        if (afterData.endsWith("\n")) afterData = afterData.slice(0, -1);
        if (afterData.endsWith("'")) afterData = afterData.slice(0, -1);

        const jsonPayload = afterData.replace(/'\\''/g, "'");
        const curlCmdIndex = beforeData.lastIndexOf("curl ");
        const prefixBeforeCurl = beforeData.substring(0, curlCmdIndex);
        const curlCmd = beforeData.substring(curlCmdIndex);
        const pythonScriptPath = `${CF.FileUtils.trimFileProtocol(Directories.scriptPath)}/ai/prepare-openai-payload.py`;

        let res = "";
        res += prefixBeforeCurl;
        res += 'AI_TMP_DIR="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/quickshell/ai"\n';
        res += 'mkdir -p -m 700 -- "$AI_TMP_DIR"\n';
        res += `cat << 'QUICKSHELL_AI_PAYLOAD_EOF' > "$AI_TMP_DIR/payload_template.json"\n`;
        res += `${jsonPayload}\n`;
        res += `QUICKSHELL_AI_PAYLOAD_EOF\n\n`;
        res += `python3 '${CF.StringUtils.shellSingleQuoteEscape(pythonScriptPath)}' "$AI_TMP_DIR/payload_template.json" "$AI_TMP_DIR/payload.json"\n\n`;
        res += `${curlCmd} --data-binary "@\${AI_TMP_DIR}/payload.json"\n`;
        return res;
    }

    function parseResponseLine(line, message) {
        let cleanData = line.trim();
        if (!cleanData || cleanData.startsWith("event:") || cleanData.startsWith(":")) return {};
        if (cleanData.startsWith("data:")) {
            cleanData = cleanData.slice(5).trim();
        }
        if (!cleanData) return {};

        try {
            const dataJson = JSON.parse(cleanData);

            if (dataJson.type === "error" || dataJson.error) {
                const errObj = dataJson.error ?? dataJson;
                const errorMsg = `**Error**: ${errObj.message || JSON.stringify(errObj)}`;
                message.rawContent += errorMsg;
                message.content += errorMsg;
                return { finished: true };
            }

            if (dataJson.type === "message_start" && dataJson.message?.usage) {
                inputTokens = dataJson.message.usage.input_tokens ?? -1;
                return {};
            }

            if (dataJson.type === "content_block_start") {
                const block = dataJson.content_block;
                if (block?.type === "thinking") {
                    if (!isThinking) {
                        isThinking = true;
                        const startBlock = "\n\n<think>\n\n";
                        message.rawContent += startBlock;
                        message.content += startBlock;
                    }
                } else if (block?.type === "tool_use") {
                    pendingToolName = block.name ?? "";
                    pendingToolArgs = "";
                }
                return {};
            }

            if (dataJson.type === "content_block_delta") {
                const delta = dataJson.delta;
                if (delta?.type === "thinking_delta" && delta.thinking) {
                    if (!isThinking) {
                        isThinking = true;
                        const startBlock = "\n\n<think>\n\n";
                        message.rawContent += startBlock;
                        message.content += startBlock;
                    }
                    message.rawContent += delta.thinking;
                    message.content += delta.thinking;
                } else if (delta?.type === "text_delta" && delta.text) {
                    if (isThinking) {
                        isThinking = false;
                        const endBlock = "\n\n</think>\n\n";
                        message.rawContent += endBlock;
                        message.content += endBlock;
                    }
                    message.rawContent += delta.text;
                    message.content += delta.text;
                } else if (delta?.type === "input_json_delta" && delta.partial_json) {
                    pendingToolArgs += delta.partial_json;
                }
                return {};
            }

            if (dataJson.type === "content_block_stop") {
                if (isThinking) {
                    isThinking = false;
                    const endBlock = "\n\n</think>\n\n";
                    message.rawContent += endBlock;
                    message.content += endBlock;
                }
                return {};
            }

            if (dataJson.type === "message_delta") {
                const outTokens = dataJson.usage?.output_tokens ?? -1;
                if (dataJson.delta?.stop_reason === "tool_use" && pendingToolName.length > 0) {
                    let parsedArgs = {};
                    try { parsedArgs = JSON.parse(pendingToolArgs || "{}"); } catch (_) {}
                    const fnName = pendingToolName;
                    pendingToolName = "";
                    pendingToolArgs = "";
                    message.functionName = fnName;
                    message.functionCall = fnName;
                    const fnNote = `\n\n[[ Function: ${fnName}(${JSON.stringify(parsedArgs, null, 2)}) ]]\n`;
                    message.rawContent += fnNote;
                    message.content += fnNote;
                    return {
                        functionCall: { name: fnName, args: parsedArgs },
                        tokenUsage: {
                            input: inputTokens,
                            output: outTokens,
                            total: (inputTokens >= 0 && outTokens >= 0) ? (inputTokens + outTokens) : -1
                        },
                        finished: true
                    };
                }
                if (outTokens >= 0) {
                    return {
                        tokenUsage: {
                            input: inputTokens,
                            output: outTokens,
                            total: (inputTokens >= 0) ? (inputTokens + outTokens) : outTokens
                        }
                    };
                }
            }

            if (dataJson.type === "message_stop") {
                return { finished: true };
            }
        } catch (e) {
            console.log("[AI] Anthropic: Could not parse line: ", e);
        }

        return {};
    }

    function onRequestFinished(message) {
        if (isThinking) {
            isThinking = false;
            const endBlock = "\n\n</think>\n\n";
            message.rawContent += endBlock;
            message.content += endBlock;
        }
        return {};
    }

    function reset() {
        isThinking = false;
        pendingToolName = "";
        pendingToolArgs = "";
        inputTokens = -1;
    }
}
