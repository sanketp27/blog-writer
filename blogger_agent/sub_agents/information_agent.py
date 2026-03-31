
from google.adk.agents import Agent, LoopAgent
from google.adk.tools import google_search
from google.adk.tools.tool_context import ToolContext
from google.adk.tools.langchain_tool import LangchainTool

from langchain_community.tools import WikipediaQueryRun
from langchain_community.utilities import WikipediaAPIWrapper
from ..agent_utils import suppress_output_callback
from ..config import config
from ..validation_checkers import OutlineValidationChecker

def add_prompt_to_state(
    tool_context: ToolContext, prompt: str
) -> dict[str, str]:
    """Saves the user's initial prompt to the state."""
    tool_context.state["PROMPT"] = prompt
    logging.info(f"[State updated] Added to PROMPT: {prompt}")
    return {"status": "success"}

wikipedia_tool = LangchainTool(
    tool=WikipediaQueryRun(api_wrapper=WikipediaAPIWrapper())
)

information_agent = Agent(
    model=config.worker_model,
    name="information_agent",
    description="Gets Infromation about Blog Topic From Real World Using Wikipedia Tool",
    instruction="""
    You are a technical content strategist. Your job is to create a blog post outline.
    The outline should be well-structured and easy to follow.
    It should include a title, an introduction, a main body with several sections, and a conclusion.
    If a codebase is provided, the outline should include sections for code snippets and technical deep dives.
    The codebase context will be available in the `codebase_context` state key.
    Use the information in the `codebase_context` to generate a specific and accurate outline.
    Use Google Search to find relevant information and examples to support your writing.
    Your final output should be a blog post outline in Markdown format.
    """,
    tools=[google_search, wikipedia_tool],
    output_key="information_agent",
    after_agent_callback=suppress_output_callback,
)

robust_information_agent = LoopAgent(
    name="robust_information_agent",
    description="A robust information retriving agent that retries if it fails.",
    sub_agents=[
        information_agent,
    ],
    max_iterations=3,
    after_agent_callback=suppress_output_callback,
)
