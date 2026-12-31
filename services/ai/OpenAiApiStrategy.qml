import QtQuick
import qs.modules.common
import qs.modules.common.functions as CF

ApiStrategy {
    property bool isReasoning: false
    property string pendingToolName: ""
    property string pendingToolArgs: ""
    readonly property string localImagePrefix: "__LOCAL_IMAGE_FILE__:"
    
    function buildEndpoint(model: AiModel): string {
        // console.log("[AI] Endpoint: " + model.endpoint);
        return model.endpoint;
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        const hasPendingFile = (filePath && filePath.length > 0);

        let formattedMessages = [
            { role: "system", content: systemPrompt }
        ];

        for (let i = 0; i < messages.length; i++) {
            const message = messages[i];
            const isLastMessage = (i === messages.length - 1);

            let imagePath = "";
            if (isLastMessage && hasPendingFile) {
                imagePath = CF.FileUtils.trimFileProtocol(filePath);
            } else if (message.localFilePath && message.localFilePath.length > 0) {
                imagePath = CF.FileUtils.trimFileProtocol(message.localFilePath);
            }

            if (imagePath.length > 0 && message.role === "user") {
                formattedMessages.push({
                    "role": message.role,
                    "content": [
                        {
                            "type": "text",
                            "text": message.rawContent
                        },
                        {
                            "type": "image_url",
                            "image_url": {
                                "url": `${localImagePrefix}${imagePath}`
                            }
                        }
                    ]
                });
            } else {
                formattedMessages.push({
                    "role": message.role,
                    "content": message.rawContent
                });
            }
        }

        let baseData = {
            "model": model.model,
            "messages": formattedMessages,
            "stream": true,
            "temperature": temperature,
        };
        if (tools && tools.length > 0) {
            baseData.tools = tools;
        }
        return model.extraParams ? Object.assign({}, baseData, model.extraParams) : baseData;
    }

    function buildAuthorizationHeader(apiKeyEnvVarName: string): string {
        return `-H "Authorization: Bearer \$\{${apiKeyEnvVarName}\}"`;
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
        // Remove 'data: ' prefix if present and trim whitespace
        let cleanData = line.trim();
        if (cleanData.startsWith("data:")) {
            cleanData = cleanData.slice(5).trim();
        }

        // console.log("[AI] OpenAI: Data:", cleanData);
        
        // Handle special cases
        if (!cleanData || cleanData.startsWith(":")) return {};
        if (cleanData === "[DONE]") {
            if (isReasoning) {
                isReasoning = false;
                const endBlock = "\n\n</think>\n\n";
                message.content += endBlock;
                message.rawContent += endBlock;
            }
            if (pendingToolName.length > 0) {
                let parsedArgs = {};
                try { parsedArgs = JSON.parse(pendingToolArgs || "{}"); } catch (_) {}
                const fnName = pendingToolName;
                pendingToolName = "";
                pendingToolArgs = "";
                message.functionName = fnName;
                message.functionCall = fnName;
                const newContent = `\n\n[[ Function: ${fnName}(${JSON.stringify(parsedArgs, null, 2)}) ]]\n`;
                message.rawContent += newContent;
                message.content += newContent;
                return { functionCall: { name: fnName, args: parsedArgs }, finished: true };
            }
            return { finished: true };
        }
        
        // Real stuff
        try {
            const dataJson = JSON.parse(cleanData);

            // Error response handling
            if (dataJson.error) {
                const errorMsg = `**Error**: ${dataJson.error.message || JSON.stringify(dataJson.error)}`;
                message.rawContent += errorMsg;
                message.content += errorMsg;
                return { finished: true };
            }

            let newContent = "";

            const choice = dataJson.choices?.[0];
            const delta = choice?.delta;
            const responseContent = delta?.content || dataJson.message?.content;
            const responseReasoning = delta?.reasoning || delta?.reasoning_content;

            // Accumulate OpenAI streaming tool_calls
            if (delta?.tool_calls && delta.tool_calls.length > 0) {
                const tc = delta.tool_calls[0];
                if (tc?.function?.name) pendingToolName = tc.function.name;
                if (tc?.function?.arguments) pendingToolArgs += tc.function.arguments;
            }

            if (responseContent && responseContent.length > 0) {
                if (isReasoning) {
                    isReasoning = false;
                    const endBlock = "\n\n</think>\n\n";
                    message.content += endBlock;
                    message.rawContent += endBlock;
                }
                newContent = responseContent;
            } else if (responseReasoning && responseReasoning.length > 0) {
                if (!isReasoning) {
                    isReasoning = true;
                    const startBlock = "\n\n<think>\n\n";
                    message.rawContent += startBlock;
                    message.content += startBlock;
                }
                newContent = responseReasoning;
            }

            message.content += newContent;
            message.rawContent += newContent;

            if (choice?.finish_reason === "tool_calls" && pendingToolName.length > 0) {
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
                return { functionCall: { name: fnName, args: parsedArgs }, finished: true };
            }

            // Usage metadata
            if (dataJson.usage) {
                return {
                    tokenUsage: {
                        input: dataJson.usage.prompt_tokens ?? -1,
                        output: dataJson.usage.completion_tokens ?? -1,
                        total: dataJson.usage.total_tokens ?? -1
                    }
                };
            }

            if (dataJson.done) {
                return { finished: true };
            }
            
        } catch (e) {
            console.log("[AI] OpenAI: Could not parse line: ", e);
            message.rawContent += line;
            message.content += line;
        }
        
        return {};
    }
    
    function onRequestFinished(message) {
        // OpenAI format doesn't need special finish handling
        return {};
    }
    
    function reset() {
        isReasoning = false;
        pendingToolName = "";
        pendingToolArgs = "";
    }

}
